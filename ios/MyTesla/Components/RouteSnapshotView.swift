import SwiftUI
import MapKit
import UIKit

enum RouteSnapshotStyle: String, Hashable {
    case blue
    case speedColored
}

/// Lightweight cached static map snapshot with GCJ-02 route overlay for `RecentDriveCard` and share posters.
/// Supports off-main-thread rendering, cancellation, and speed-colored segments.
struct RouteSnapshotView: View {
    private let points: [RoutePoint]
    private let coordsOnly: [CoordPoint]?
    private let style: RouteSnapshotStyle
    private let snapshotSize: CGSize
    private let showEndpoints: Bool

    @State private var snapshotImage: UIImage?

    init(
        points: [RoutePoint],
        style: RouteSnapshotStyle = .blue,
        size: CGSize = CGSize(width: 210, height: 190),
        showEndpoints: Bool = true
    ) {
        self.points = points
        self.coordsOnly = nil
        self.style = style
        self.snapshotSize = size
        self.showEndpoints = showEndpoints
    }

    init(
        coords: [CoordPoint],
        style: RouteSnapshotStyle = .blue,
        size: CGSize = CGSize(width: 210, height: 190),
        showEndpoints: Bool = true
    ) {
        self.points = []
        self.coordsOnly = coords
        self.style = style
        self.snapshotSize = size
        self.showEndpoints = showEndpoints
    }

    private var cacheKey: String {
        if let coordsOnly {
            guard let first = coordsOnly.first, let last = coordsOnly.last else { return "empty" }
            return String(format: "c_%@_%dx%d_%d_%.4f_%.4f_%.4f_%.4f", style.rawValue, Int(snapshotSize.width), Int(snapshotSize.height), coordsOnly.count, first.lat, first.lon, last.lat, last.lon)
        }
        guard let first = points.first, let last = points.last else { return "empty" }
        return String(format: "p_%@_%dx%d_%d_%.4f_%.4f_%.4f_%.4f", style.rawValue, Int(snapshotSize.width), Int(snapshotSize.height), points.count, first.lat, first.lon, last.lat, last.lon)
    }

    var body: some View {
        Group {
            if let img = snapshotImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(hex: 0xEEF4FA)
            }
        }
        .task(id: cacheKey) {
            let resolvedPoints: [RoutePoint]
            if let coordsOnly {
                guard coordsOnly.count >= 2 else { return }
                resolvedPoints = coordsOnly.map { RoutePoint(lat: $0.lat, lon: $0.lon, speed: 50) }
            } else {
                guard points.count >= 2 else { return }
                resolvedPoints = points
            }

            if let cached = RouteSnapshotCache.shared.object(forKey: cacheKey as NSString) {
                snapshotImage = cached
                return
            }
            let rendered = await Self.renderSnapshot(
                points: resolvedPoints,
                size: snapshotSize,
                style: style,
                showEndpoints: showEndpoints
            )
            if !Task.isCancelled, let rendered {
                RouteSnapshotCache.shared.setObject(rendered, forKey: cacheKey as NSString)
                snapshotImage = rendered
            }
        }
    }

    static func renderSnapshot(
        points: [RoutePoint],
        size: CGSize,
        style: RouteSnapshotStyle = .blue,
        showEndpoints: Bool = true
    ) async -> UIImage? {
        guard points.count >= 2 else { return nil }
        let gcjCoords = points.map {
            CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon))
        }

        let key = String(
            format: "snap_%@_%dx%d_%d_%.4f_%.4f_%.4f_%.4f_%d",
            style.rawValue, Int(size.width), Int(size.height), points.count,
            points.first?.lat ?? 0, points.first?.lon ?? 0,
            points.last?.lat ?? 0, points.last?.lon ?? 0,
            showEndpoints ? 1 : 0
        )
        if let cached = RouteSnapshotCache.shared.object(forKey: key as NSString) {
            return cached
        }

        var unionRect = MKMapRect.null
        for c in gcjCoords {
            let p = MKMapPoint(c)
            let r = MKMapRect(x: p.x, y: p.y, width: 1, height: 1)
            unionRect = unionRect.isNull ? r : unionRect.union(r)
        }
        let padX = max(unionRect.size.width * 0.28, 2200)
        let padY = max(unionRect.size.height * 0.34, 2200)
        let paddedRect = unionRect.insetBy(dx: -padX, dy: -padY)

        let options = MKMapSnapshotter.Options()
        options.mapRect = paddedRect
        options.size = size
        options.scale = 2.0
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = false

        let snapshotter = MKMapSnapshotter(options: options)
        let result: UIImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                snapshotter.start(with: DispatchQueue.global(qos: .userInitiated)) { snapshot, _ in
                    guard let snapshot else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let renderer = UIGraphicsImageRenderer(size: size)
                    let finalImg = renderer.image { _ in
                        snapshot.image.draw(at: .zero)
                        if style == .speedColored {
                            var bandStart = 0
                            var currentBand = RouteMapView.speedBand(for: points[0].speed)
                            for i in 1..<(gcjCoords.count - 1) {
                                let band = RouteMapView.speedBand(for: points[i].speed)
                                if band != currentBand {
                                    Self.strokeSegment(gcjCoords[bandStart...i], snapshot: snapshot, color: RouteMapView.color(forBand: currentBand), width: 4.2)
                                    bandStart = i
                                    currentBand = band
                                }
                            }
                            Self.strokeSegment(gcjCoords[bandStart...(gcjCoords.count - 1)], snapshot: snapshot, color: RouteMapView.color(forBand: currentBand), width: 4.2)
                        } else {
                            Self.strokeSegment(gcjCoords[0...(gcjCoords.count - 1)], snapshot: snapshot, color: UIColor(red: 0, green: 122/255, blue: 1, alpha: 0.78), width: 4.0)
                        }

                        if showEndpoints {
                            if let s = gcjCoords.first {
                                let sp = snapshot.point(for: s)
                                UIColor.white.setFill()
                                UIBezierPath(ovalIn: CGRect(x: sp.x - 5, y: sp.y - 5, width: 10, height: 10)).fill()
                                UIColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 0.95).setFill()
                                UIBezierPath(ovalIn: CGRect(x: sp.x - 3.5, y: sp.y - 3.5, width: 7, height: 7)).fill()
                            }
                            if let e = gcjCoords.last {
                                let ep = snapshot.point(for: e)
                                UIColor.white.setFill()
                                UIBezierPath(ovalIn: CGRect(x: ep.x - 5, y: ep.y - 5, width: 10, height: 10)).fill()
                                UIColor(red: 255/255, green: 59/255, blue: 48/255, alpha: 0.95).setFill()
                                UIBezierPath(ovalIn: CGRect(x: ep.x - 3.5, y: ep.y - 3.5, width: 7, height: 7)).fill()
                            }
                        }
                    }
                    continuation.resume(returning: finalImg)
                }
            }
        } onCancel: {
            snapshotter.cancel()
        }

        if let result {
            RouteSnapshotCache.shared.setObject(result, forKey: key as NSString)
        }
        return result
    }

    private static func strokeSegment(
        _ slice: ArraySlice<CLLocationCoordinate2D>,
        snapshot: MKMapSnapshotter.Snapshot,
        color: UIColor,
        width: CGFloat
    ) {
        guard slice.count >= 2 else { return }
        let path = UIBezierPath()
        var isFirst = true
        for coord in slice {
            let pt = snapshot.point(for: coord)
            if isFirst {
                path.move(to: pt)
                isFirst = false
            } else {
                path.addLine(to: pt)
            }
        }
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
}

private enum RouteSnapshotCache {
    static let shared: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 18
        return c
    }()
}

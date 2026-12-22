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

    private var resolvedPoints: [RoutePoint] {
        if let coordsOnly {
            return Self.resolvePoints(from: coordsOnly)
        }
        return points
    }

    private var cacheKey: String {
        let pts = resolvedPoints
        guard let first = pts.first, let last = pts.last else { return "empty" }
        let speedSum = Int(pts.reduce(0.0) { $0 + $1.speed }.rounded())
        return String(
            format: "v2_%@_%dx%d_%d_%d_%.4f_%.4f_%.4f_%.4f_%d",
            style.rawValue, Int(snapshotSize.width), Int(snapshotSize.height), pts.count, speedSum,
            first.lat, first.lon, last.lat, last.lon, showEndpoints ? 1 : 0
        )
    }

    static func resolvePoints(from coords: [CoordPoint]) -> [RoutePoint] {
        guard !coords.isEmpty else { return [] }
        if coords.contains(where: { $0.speed != nil }) {
            return coords.map { RoutePoint(lat: $0.lat, lon: $0.lon, speed: $0.speed ?? 0.0) }
        }
        // Fallback for older caches/backends without per-point speed: infer relative speed from segment spacing.
        var segSpeeds = Array(repeating: 45.0, count: coords.count)
        if coords.count >= 2 {
            var dists: [Double] = []
            dists.reserveCapacity(coords.count - 1)
            for i in 0..<(coords.count - 1) {
                let a = CLLocation(latitude: coords[i].lat, longitude: coords[i].lon)
                let b = CLLocation(latitude: coords[i + 1].lat, longitude: coords[i + 1].lon)
                dists.append(a.distance(from: b))
            }
            let minD = dists.min() ?? 0
            let maxD = dists.max() ?? 0
            let span = maxD - minD
            if span > 1.0 {
                for i in 0..<coords.count {
                    let prevD = i > 0 ? dists[i - 1] : dists[0]
                    let nextD = i < dists.count ? dists[i] : dists[dists.count - 1]
                    let avgD = (prevD + nextD) * 0.5
                    let norm = max(0.0, min(1.0, (avgD - minD) / span))
                    segSpeeds[i] = 15.0 + norm * 70.0
                }
            }
        }
        return zip(coords, segSpeeds).map { RoutePoint(lat: $0.lat, lon: $0.lon, speed: $1) }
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
            let pts = resolvedPoints
            guard pts.count >= 2 else { return }

            if let cached = RouteSnapshotCache.shared.object(forKey: cacheKey as NSString) {
                snapshotImage = cached
                return
            }
            let rendered = await Self.renderSnapshot(
                points: pts,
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

        let speedSum = Int(points.reduce(0.0) { $0 + $1.speed }.rounded())
        let key = String(
            format: "v2_snap_%@_%dx%d_%d_%d_%.4f_%.4f_%.4f_%.4f_%d",
            style.rawValue, Int(size.width), Int(size.height), points.count, speedSum,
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
                    let finalImg = renderer.image { context in
                        snapshot.image.draw(at: .zero)
                        if style == .speedColored {
                            // Subtle white halo underneath for legibility across roads and parks
                            Self.strokeSegment(
                                gcjCoords[0...(gcjCoords.count - 1)],
                                snapshot: snapshot,
                                color: UIColor.white.withAlphaComponent(0.72),
                                width: 6.2
                            )
                            let cgCtx = context.cgContext
                            let colorSpace = CGColorSpaceCreateDeviceRGB()
                            let locations: [CGFloat] = [0.0, 1.0]
                            for i in 0..<(gcjCoords.count - 1) {
                                let p0 = snapshot.point(for: gcjCoords[i])
                                let p1 = snapshot.point(for: gcjCoords[i + 1])
                                if hypot(p1.x - p0.x, p1.y - p0.y) < 0.25 {
                                    continue
                                }
                                let c0 = RouteMapView.gradientColor(forSpeed: points[i].speed)
                                let c1 = RouteMapView.gradientColor(forSpeed: points[i + 1].speed)
                                let segPath = CGMutablePath()
                                segPath.move(to: p0)
                                segPath.addLine(to: p1)
                                let stroked = segPath.copy(
                                    strokingWithWidth: 4.2,
                                    lineCap: .round,
                                    lineJoin: .round,
                                    miterLimit: 2
                                )
                                guard let gradient = CGGradient(
                                    colorsSpace: colorSpace,
                                    colors: [c0.cgColor, c1.cgColor] as CFArray,
                                    locations: locations
                                ) else {
                                    continue
                                }
                                cgCtx.saveGState()
                                cgCtx.addPath(stroked)
                                cgCtx.clip()
                                cgCtx.drawLinearGradient(
                                    gradient,
                                    start: p0,
                                    end: p1,
                                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                                )
                                cgCtx.restoreGState()
                            }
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

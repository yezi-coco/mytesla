import SwiftUI
import MapKit

enum RouteMapMode {
    case thumbnail
    case detail
    case speedColored
}

final class SpeedColoredPolyline: MKPolyline {
    var segmentColor: UIColor = .systemBlue
}

final class RouteCasingPolyline: MKPolyline {}

final class GradientRoutePolyline: MKPolyline {
    var gradientColors: [UIColor] = []
    var gradientLocations: [CGFloat] = []
}

final class RouteEndpointAnnotation: NSObject, MKAnnotation {
    enum Kind: Hashable { case start, end, highlight }
    let kind: Kind
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(kind: Kind, coordinate: CLLocationCoordinate2D) {
        self.kind = kind
        self.coordinate = coordinate
    }
}

struct RouteMapView: UIViewRepresentable {
    let points: [RoutePoint]
    var mode: RouteMapMode = .detail
    var highlightPoint: RoutePoint? = nil
    var showEndpoints: Bool = true
    var edgeInsets: UIEdgeInsets = UIEdgeInsets(top: 56, left: 32, bottom: 48, right: 32)
    var isInteractive: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.isScrollEnabled = isInteractive
        map.isZoomEnabled = isInteractive
        map.isUserInteractionEnabled = isInteractive
        map.showsCompass = false
        map.showsScale = false
        map.pointOfInterestFilter = mode == .thumbnail ? .excludingAll : .includingAll
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        mapView.isScrollEnabled = isInteractive
        mapView.isZoomEnabled = isInteractive
        mapView.isUserInteractionEnabled = isInteractive

        let speedSum = Int(points.reduce(0.0) { $0 + $1.speed }.rounded())
        let signature = "\(points.count)_\(speedSum)_\(points.first?.lat ?? 0)_\(points.last?.lat ?? 0)_\(mode)_\(showEndpoints)"
        if context.coordinator.lastSignature != signature {
            context.coordinator.lastSignature = signature
            context.coordinator.highlightAnnotation = nil
            mapView.removeOverlays(mapView.overlays)
            mapView.removeAnnotations(mapView.annotations)

            let gcjCoords = points.map { CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }

            if gcjCoords.count >= 2 {
                if mode == .speedColored {
                    let casing = RouteCasingPolyline(coordinates: gcjCoords, count: gcjCoords.count)
                    mapView.addOverlay(casing)

                    // Build cumulative arc-length normalized gradient stops for smooth continuous coloring
                    let mapPoints = gcjCoords.map { MKMapPoint($0) }
                    var cumDist: [Double] = [0.0]
                    cumDist.reserveCapacity(mapPoints.count)
                    for i in 1..<mapPoints.count {
                        let d = mapPoints[i - 1].distance(to: mapPoints[i])
                        cumDist.append(cumDist[i - 1] + d)
                    }
                    let totalDist = cumDist.last ?? 0.0

                    var gradColors: [UIColor] = []
                    var gradLocations: [CGFloat] = []
                    if totalDist > 0 {
                        gradColors.reserveCapacity(gcjCoords.count)
                        gradLocations.reserveCapacity(gcjCoords.count)
                        for i in 0..<gcjCoords.count {
                            let loc = CGFloat(cumDist[i] / totalDist)
                            let col = Self.gradientColor(forSpeed: points[i].speed)
                            if let lastLoc = gradLocations.last {
                                if loc - lastLoc < 0.00001 {
                                    // Keep last stop at exact end
                                    if i == gcjCoords.count - 1 {
                                        gradColors[gradColors.count - 1] = col
                                        gradLocations[gradLocations.count - 1] = 1.0
                                    }
                                    continue
                                }
                            }
                            gradColors.append(col)
                            gradLocations.append(i == 0 ? 0.0 : (i == gcjCoords.count - 1 ? 1.0 : loc))
                        }
                        if gradLocations.count == 1 {
                            gradColors.append(Self.gradientColor(forSpeed: points.last?.speed ?? 0))
                            gradLocations.append(1.0)
                        } else if let last = gradLocations.last, last < 1.0 {
                            gradLocations[gradLocations.count - 1] = 1.0
                        }
                    } else {
                        gradColors = [
                            Self.gradientColor(forSpeed: points.first?.speed ?? 0),
                            Self.gradientColor(forSpeed: points.last?.speed ?? 0)
                        ]
                        gradLocations = [0.0, 1.0]
                    }

                    let gradPoly = GradientRoutePolyline(coordinates: gcjCoords, count: gcjCoords.count)
                    gradPoly.gradientColors = gradColors
                    gradPoly.gradientLocations = gradLocations
                    mapView.addOverlay(gradPoly)
                } else {
                    let poly = SpeedColoredPolyline(coordinates: gcjCoords, count: gcjCoords.count)
                    poly.segmentColor = mode == .thumbnail ? UIColor(red: 0, green: 122/255, blue: 1, alpha: 0.48) : UIColor(red: 0, green: 122/255, blue: 1, alpha: 0.95)
                    mapView.addOverlay(poly)
                }

                if showEndpoints && mode != .thumbnail {
                    if let first = gcjCoords.first {
                        mapView.addAnnotation(RouteEndpointAnnotation(kind: .start, coordinate: first))
                    }
                    if let last = gcjCoords.last {
                        mapView.addAnnotation(RouteEndpointAnnotation(kind: .end, coordinate: last))
                    }
                }

                var unionRect = MKMapRect.null
                for c in gcjCoords {
                    let p = MKMapPoint(c)
                    let r = MKMapRect(x: p.x, y: p.y, width: 1, height: 1)
                    unionRect = unionRect.isNull ? r : unionRect.union(r)
                }
                mapView.setVisibleMapRect(unionRect, edgePadding: edgeInsets, animated: false)
            }
        }

        // Reuse the same highlight annotation and update coordinate in place (zero per-frame destroy/recreate)
        if let hp = highlightPoint {
            let gcj = CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: hp.lat, longitude: hp.lon))
            if let existing = context.coordinator.highlightAnnotation {
                existing.coordinate = gcj
            } else {
                let ann = RouteEndpointAnnotation(kind: .highlight, coordinate: gcj)
                context.coordinator.highlightAnnotation = ann
                mapView.addAnnotation(ann)
            }
        } else if let existing = context.coordinator.highlightAnnotation {
            mapView.removeAnnotation(existing)
            context.coordinator.highlightAnnotation = nil
        }
    }

    static func speedBand(for speedKmh: Double) -> Int {
        if speedKmh < 20 { return 0 }
        if speedKmh < 40 { return 1 }
        if speedKmh < 80 { return 2 }
        return 3
    }

    static func color(forBand band: Int) -> UIColor {
        switch band {
        case 0: return UIColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1) // red
        case 1: return UIColor(red: 245/255, green: 158/255, blue: 11/255, alpha: 1) // orange
        case 2: return UIColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 1) // green
        default: return UIColor(red: 22/255, green: 163/255, blue: 74/255, alpha: 1) // dark green
        }
    }

    /// Smooth continuous speed-to-color gradient aligned with DriveDetail's speed-distribution legend.
    static func gradientColor(forSpeed speedKmh: Double) -> UIColor {
        let stops: [(speed: Double, r: CGFloat, g: CGFloat, b: CGFloat)] = [
            (0.0,   239/255,  68/255,  68/255), // red (stopped / congested)
            (20.0,  245/255, 158/255,  11/255), // amber/orange (slow)
            (45.0,   52/255, 199/255,  89/255), // bright green (cruising)
            (85.0,   22/255, 163/255,  74/255), // deep green (expressway)
            (120.0,  15/255, 118/255, 110/255)  // deep emerald-teal (highway fast)
        ]
        let clamped = max(0.0, min(120.0, speedKmh))
        if clamped <= stops[0].speed {
            let s = stops[0]
            return UIColor(red: s.r, green: s.g, blue: s.b, alpha: 1.0)
        }
        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if clamped <= b.speed {
                let t = CGFloat((clamped - a.speed) / (b.speed - a.speed))
                return UIColor(
                    red: a.r + (b.r - a.r) * t,
                    green: a.g + (b.g - a.g) * t,
                    blue: a.b + (b.b - a.b) * t,
                    alpha: 1.0
                )
            }
        }
        let last = stops[stops.count - 1]
        return UIColor(red: last.r, green: last.g, blue: last.b, alpha: 1.0)
    }

    private static let markerImages: [RouteEndpointAnnotation.Kind: UIImage] = {
        var dict: [RouteEndpointAnnotation.Kind: UIImage] = [:]
        for kind in [RouteEndpointAnnotation.Kind.start, .end, .highlight] {
            let size: CGFloat = kind == .highlight ? 14.5 : 11.5
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
            dict[kind] = renderer.image { ctx in
                let rect = CGRect(x: 1, y: 1, width: size - 2, height: size - 2)
                UIColor.white.setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
                let color: UIColor
                switch kind {
                case .start: color = UIColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 1)
                case .end: color = UIColor(red: 255/255, green: 59/255, blue: 48/255, alpha: 1)
                case .highlight: color = UIColor(red: 0, green: 122/255, blue: 1, alpha: 1)
                }
                color.setFill()
                ctx.cgContext.fillEllipse(in: rect.insetBy(dx: 1.5, dy: 1.5))
            }
        }
        return dict
    }()

    final class Coordinator: NSObject, MKMapViewDelegate {
        var lastSignature: String = ""
        var highlightAnnotation: RouteEndpointAnnotation?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let casing = overlay as? RouteCasingPolyline {
                let renderer = MKPolylineRenderer(polyline: casing)
                renderer.strokeColor = UIColor.white.withAlphaComponent(0.60)
                renderer.lineWidth = 4.5
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            if let grad = overlay as? GradientRoutePolyline {
                let renderer = MKGradientPolylineRenderer(polyline: grad)
                if grad.gradientColors.count >= 2 && grad.gradientColors.count == grad.gradientLocations.count {
                    renderer.setColors(grad.gradientColors, locations: grad.gradientLocations)
                } else {
                    renderer.strokeColor = grad.gradientColors.first ?? .systemGreen
                }
                renderer.lineWidth = 3.0
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            if let poly = overlay as? SpeedColoredPolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.strokeColor = poly.segmentColor
                renderer.lineWidth = 3.0
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let ep = annotation as? RouteEndpointAnnotation else { return nil }
            let id = "ep_\(ep.kind)"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: id) ?? MKAnnotationView(annotation: ep, reuseIdentifier: id)
            view.annotation = ep
            view.image = RouteMapView.markerImages[ep.kind]
            return view
        }
    }
}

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

        let signature = "\(points.count)_\(points.first?.lat ?? 0)_\(points.last?.lat ?? 0)_\(mode)_\(showEndpoints)"
        if context.coordinator.lastSignature != signature {
            context.coordinator.lastSignature = signature
            context.coordinator.highlightAnnotation = nil
            mapView.removeOverlays(mapView.overlays)
            mapView.removeAnnotations(mapView.annotations)

            let gcjCoords = points.map { CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }

            if gcjCoords.count >= 2 {
                if mode == .speedColored {
                    // Coalesce consecutive points sharing the same speed band into one polyline
                    var bandStart = 0
                    var currentBand = Self.speedBand(for: points[0].speed)
                    for i in 1..<(gcjCoords.count - 1) {
                        let band = Self.speedBand(for: points[i].speed)
                        if band != currentBand {
                            let slice = Array(gcjCoords[bandStart...i])
                            let seg = SpeedColoredPolyline(coordinates: slice, count: slice.count)
                            seg.segmentColor = Self.color(forBand: currentBand)
                            mapView.addOverlay(seg)
                            bandStart = i
                            currentBand = band
                        }
                    }
                    let tailSlice = Array(gcjCoords[bandStart...(gcjCoords.count - 1)])
                    if tailSlice.count >= 2 {
                        let seg = SpeedColoredPolyline(coordinates: tailSlice, count: tailSlice.count)
                        seg.segmentColor = Self.color(forBand: currentBand)
                        mapView.addOverlay(seg)
                    }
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

    private static let markerImages: [RouteEndpointAnnotation.Kind: UIImage] = {
        var dict: [RouteEndpointAnnotation.Kind: UIImage] = [:]
        for kind in [RouteEndpointAnnotation.Kind.start, .end, .highlight] {
            let size: CGFloat = kind == .highlight ? 16 : 13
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
            if let poly = overlay as? SpeedColoredPolyline {
                let renderer = MKPolylineRenderer(polyline: poly)
                renderer.strokeColor = poly.segmentColor
                renderer.lineWidth = 4.5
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

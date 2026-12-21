import SwiftUI
import MapKit

struct FootprintMapView: UIViewRepresentable {
    let cities: [LitCity]

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = config
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let sig = cities.map(\.name).sorted().joined(separator: ",")
        guard context.coordinator.lastSignature != sig else { return }
        context.coordinator.lastSignature = sig

        mapView.removeOverlays(mapView.overlays)
        var unionRect = MKMapRect.null

        for city in cities {
            for poly in city.polygons {
                guard let outer = poly.first, outer.count >= 3 else { continue }
                let coords = outer.map { pt -> CLLocationCoordinate2D in
                    CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: pt[1], longitude: pt[0]))
                }
                let mkPoly = MKPolygon(coordinates: coords, count: coords.count)
                mapView.addOverlay(mkPoly)
                unionRect = unionRect.isNull ? mkPoly.boundingMapRect : unionRect.union(mkPoly.boundingMapRect)
            }
        }

        if !unionRect.isNull {
            mapView.setVisibleMapRect(
                unionRect,
                edgePadding: UIEdgeInsets(top: 120, left: 60, bottom: 200, right: 60),
                animated: true
            )
        } else {
            // Default view centered around East China / Hangzhou
            let center = CoordTransform.wgs84ToGcj02(CLLocationCoordinate2D(latitude: 30.25, longitude: 120.16))
            mapView.setRegion(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 3.5, longitudeDelta: 3.5)), animated: false)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var lastSignature: String = ""

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let poly = overlay as? MKPolygon {
                let renderer = MKPolygonRenderer(polygon: poly)
                renderer.fillColor = UIColor(red: 56/255, green: 189/255, blue: 248/255, alpha: 0.25)
                renderer.strokeColor = UIColor(red: 2/255, green: 132/255, blue: 199/255, alpha: 0.85)
                renderer.lineWidth = 1.2
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

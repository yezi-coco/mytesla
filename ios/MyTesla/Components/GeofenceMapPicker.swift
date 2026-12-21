import SwiftUI
import MapKit
import CoreLocation

final class GeofenceLocationHelper: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var lastLocation: CLLocationCoordinate2D?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func requestOnce() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let loc = locations.last {
            DispatchQueue.main.async {
                self.lastLocation = CoordTransform.wgs84ToGcj02(loc.coordinate)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

struct GeofenceMapPicker: UIViewRepresentable {
    @Binding var centerGCJ02: CLLocationCoordinate2D
    var radiusMeters: Double
    var recenterTrigger: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsUserLocation = true
        let region = MKCoordinateRegion(
            center: centerGCJ02,
            latitudinalMeters: max(radiusMeters * 4.5, 900),
            longitudinalMeters: max(radiusMeters * 4.5, 900)
        )
        map.setRegion(region, animated: false)
        context.coordinator.lastRecenter = recenterTrigger
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastRecenter != recenterTrigger {
            context.coordinator.lastRecenter = recenterTrigger
            let region = MKCoordinateRegion(
                center: centerGCJ02,
                latitudinalMeters: max(radiusMeters * 4.5, 900),
                longitudinalMeters: max(radiusMeters * 4.5, 900)
            )
            mapView.setRegion(region, animated: true)
        }
        context.coordinator.syncCircleOverlay(on: mapView, center: mapView.centerCoordinate, radius: radiusMeters)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: GeofenceMapPicker
        var lastRecenter: Int = 0
        private var lastOverlayCenter: CLLocationCoordinate2D?
        private var lastOverlayRadius: Double = -1

        init(_ parent: GeofenceMapPicker) {
            self.parent = parent
        }

        func syncCircleOverlay(on mapView: MKMapView, center: CLLocationCoordinate2D, radius: Double) {
            if let prev = lastOverlayCenter,
               abs(prev.latitude - center.latitude) < 1e-6,
               abs(prev.longitude - center.longitude) < 1e-6,
               abs(lastOverlayRadius - radius) < 0.5 {
                return
            }
            lastOverlayCenter = center
            lastOverlayRadius = radius
            mapView.removeOverlays(mapView.overlays)
            mapView.addOverlay(MKCircle(center: center, radius: radius))
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let newCenter = mapView.centerCoordinate
            syncCircleOverlay(on: mapView, center: newCenter, radius: parent.radiusMeters)
            DispatchQueue.main.async {
                self.parent.centerGCJ02 = newCenter
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? MKCircle {
                let r = MKCircleRenderer(circle: circle)
                r.fillColor = UIColor(red: 0, green: 122/255, blue: 1, alpha: 0.16)
                r.strokeColor = UIColor(red: 0, green: 122/255, blue: 1, alpha: 0.85)
                r.lineWidth = 2
                return r
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}

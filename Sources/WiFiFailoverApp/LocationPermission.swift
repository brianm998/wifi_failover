import AppKit
import CoreLocation
import Observation

@MainActor
@Observable
final class LocationPermission: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var status: CLAuthorizationStatus = .notDetermined

    var menuMessage: String? {
        switch status {
        case .authorizedAlways:
            nil
        case .notDetermined:
            "Allow Location Services so Wi-Fi Failover can read Wi-Fi names."
        case .denied, .restricted:
            "Wi-Fi names are unavailable. Enable Wi-Fi Failover in System Settings → Privacy & Security → Location Services."
        @unknown default:
            "Location Services authorization is unavailable."
        }
    }

    func requestIfNeeded() {
        status = manager.authorizationStatus
        manager.delegate = self
        if status == .notDetermined {
            NSApp.activate()
            manager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            status = self.manager.authorizationStatus
        }
    }
}

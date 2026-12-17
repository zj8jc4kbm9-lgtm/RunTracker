import Foundation
import CoreLocation
import Combine

@MainActor
final class SharedLocationService: NSObject, ObservableObject {
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var reducedAccuracy = false
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var lastFix: RoutePoint?
    @Published private(set) var lastUpdatedAt: Date?
    @Published var errorMessage: String?

    private var recent: [RoutePoint] = []
    var readyForStart: Bool { DistanceFilter.stableStart(recent, now: Date()) }
    private let manager = CLLocationManager()
    private var hasStarted = false

    override init() {
        authorizationStatus = .notDetermined
        super.init()
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        authorizationStatus = manager.authorizationStatus
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        guard !hasStarted else { return }
        recent.removeAll()
        hasStarted = true
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        authorizationStatus = manager.authorizationStatus

        switch authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            errorMessage = "Разреши доступ к геопозиции в настройках iPhone, чтобы видеть себя на карте."
        @unknown default:
            errorMessage = "Не удалось определить разрешение на геопозицию."
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        hasStarted = false
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        reducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
        authorizationStatus = status
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            errorMessage = nil
            if hasStarted {
                manager.startUpdatingLocation()
            }
        case .denied, .restricted:
            manager.stopUpdatingLocation()
            errorMessage = "Разреши доступ к геопозиции в настройках iPhone, чтобы видеть себя на карте."
        default:
            break
        }
    }

    private func updateCoordinate(latitude: Double, longitude: Double, timestamp: Date) {
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        lastUpdatedAt = timestamp
    }
}

extension SharedLocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last,
              location.horizontalAccuracy >= 0,
              CLLocationCoordinate2DIsValid(location.coordinate) else { return }

        let fix = RoutePoint(location: location)
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        let timestamp = location.timestamp
        Task { @MainActor [weak self] in
            guard let self, self.hasStarted, timestamp <= Date().addingTimeInterval(2),
                  timestamp > (self.lastFix?.timestamp ?? .distantPast) else { return }
            self.recent.append(fix)
            if self.recent.count > 3 { self.recent.removeFirst() }
            self.lastFix = fix
            guard fix.horizontalAccuracy <= 100 else { return }
            self.updateCoordinate(
                latitude: latitude,
                longitude: longitude,
                timestamp: timestamp
            )
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let isTemporary = (error as? CLError)?.code == .locationUnknown
        guard !isTemporary else { return }
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.errorMessage = "Не удалось получить геопозицию: \(message)"
        }
    }
}

import Foundation
import CoreLocation

@MainActor
final class LocationTrackingManager: NSObject, ObservableObject {
    @Published private(set) var points: [RoutePoint] = []
    @Published private(set) var distanceMeters: Double = 0
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var isTracking = false
    @Published private(set) var isPaused = false
    @Published var errorMessage: String?

    private let locationManager = CLLocationManager()
    private var pendingStart = false
    private var accumulatedSeconds: TimeInterval = 0
    private var activeSegmentStartedAt: Date?
    private var workoutStartedAt: Date?

    var routeCoordinates: [CLLocationCoordinate2D] {
        points.map(\.coordinate)
    }

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.activityType = .fitness
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 3
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        guard !isTracking else { return }
        errorMessage = nil
        pendingStart = true

        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            beginTracking()
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            pendingStart = false
            errorMessage = "Нет доступа к геопозиции. Разреши доступ в настройках iPhone."
        @unknown default:
            pendingStart = false
            errorMessage = "Не удалось определить разрешение на геопозицию."
        }
    }

    func pause() {
        guard isTracking, !isPaused else { return }
        refreshElapsed()
        accumulatedSeconds = elapsedSeconds
        activeSegmentStartedAt = nil
        isPaused = true
        locationManager.stopUpdatingLocation()
    }

    func resume() {
        guard isTracking, isPaused else { return }
        isPaused = false
        activeSegmentStartedAt = Date()
        locationManager.startUpdatingLocation()
    }

    func finish() -> RunRecord? {
        guard isTracking else { return nil }
        refreshElapsed()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false

        let record = RunRecord(
            id: UUID(),
            startedAt: workoutStartedAt ?? Date(),
            duration: elapsedSeconds,
            distanceMeters: distanceMeters,
            points: points
        )

        isTracking = false
        isPaused = false
        activeSegmentStartedAt = nil
        pendingStart = false
        return record
    }

    func refreshElapsed() {
        if let segmentStart = activeSegmentStartedAt {
            elapsedSeconds = accumulatedSeconds + Date().timeIntervalSince(segmentStart)
        } else {
            elapsedSeconds = accumulatedSeconds
        }
    }

    func currentPaceSecondsPerKilometer() -> Double? {
        let cutoff = Date().addingTimeInterval(-30)
        let recent = points.filter { $0.timestamp >= cutoff }
        guard recent.count >= 2,
              let first = recent.first,
              let last = recent.last else { return nil }

        var recentDistance: CLLocationDistance = 0
        for index in 1..<recent.count {
            let previous = CLLocation(latitude: recent[index - 1].latitude,
                                       longitude: recent[index - 1].longitude)
            let current = CLLocation(latitude: recent[index].latitude,
                                      longitude: recent[index].longitude)
            recentDistance += current.distance(from: previous)
        }

        let seconds = last.timestamp.timeIntervalSince(first.timestamp)
        guard recentDistance >= 15, seconds > 0 else { return nil }

        let pace = seconds / (recentDistance / 1_000)
        guard pace >= 120, pace <= 1_800 else { return nil }
        return pace
    }

    private func beginTracking() {
        pendingStart = false
        points = []
        distanceMeters = 0
        elapsedSeconds = 0
        accumulatedSeconds = 0
        workoutStartedAt = Date()
        activeSegmentStartedAt = Date()
        isTracking = true
        isPaused = false

        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
    }
}

extension LocationTrackingManager: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard pendingStart else { return }

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            beginTracking()
        case .denied, .restricted:
            pendingStart = false
            errorMessage = "Нет доступа к геопозиции. Разреши доступ в настройках iPhone."
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isTracking, !isPaused else { return }

        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard location.horizontalAccuracy >= 0,
                  location.horizontalAccuracy <= 50 else { continue }

            if let previous = points.last {
                guard location.timestamp > previous.timestamp else { continue }
                let previousLocation = CLLocation(latitude: previous.latitude,
                                                   longitude: previous.longitude)
                let segmentDistance = location.distance(from: previousLocation)

                // Отсекаем явные GPS-скачки, сохраняя обычные колебания сигнала.
                guard segmentDistance < 100 else { continue }
                distanceMeters += segmentDistance
            }

            points.append(RoutePoint(location: location))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        errorMessage = "Ошибка GPS: \(error.localizedDescription)"
    }
}

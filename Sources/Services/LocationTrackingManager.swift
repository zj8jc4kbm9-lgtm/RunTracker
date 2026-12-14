import Foundation
import CoreLocation

@MainActor
final class LocationTrackingManager: NSObject, ObservableObject {
    @Published private(set) var points: [RoutePoint] = []
    @Published private(set) var distanceMeters: Double = 0
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var isTracking = false
    @Published private(set) var isPaused = false
    @Published private(set) var isRecoveredSession = false
    @Published var errorMessage: String?

    private let liveActivity = RunLiveActivity()
    private let voice = KilometerVoice()
    private var announcedKilometer = 0

    private func updateLiveActivity(force: Bool = false) {
        guard isTracking, let startedAt = workoutStartedAt else { return }
        liveActivity.update(startedAt: startedAt, distance: distanceMeters, elapsed: elapsedSeconds, running: !isPaused, force: force)
    }

    private let locationManager = CLLocationManager()
    private var pendingStart = false
    private var accumulatedSeconds: TimeInterval = 0
    private var activeSegmentStartedAt: Date?
    private var workoutStartedAt: Date?
    private var lastCheckpointAt = Date.distantPast

    private var checkpointURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("active-run.json")
    }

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
        restoreCheckpointIfAvailable()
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
        voice.stop()
        updateLiveActivity(force: true)
        locationManager.stopUpdatingLocation()
        saveCheckpoint()
    }

    func resume() {
        guard isTracking, isPaused else { return }
        guard locationManager.authorizationStatus == .authorizedAlways ||
              locationManager.authorizationStatus == .authorizedWhenInUse else {
            errorMessage = "Нет доступа к геопозиции. Проверь разрешения в настройках iPhone."
            return
        }

        isPaused = false
        isRecoveredSession = false
        activeSegmentStartedAt = Date()
        updateLiveActivity(force: true)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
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

        voice.stop()
        liveActivity.end(distance: distanceMeters, elapsed: elapsedSeconds)
        isTracking = false
        isPaused = false
        isRecoveredSession = false
        activeSegmentStartedAt = nil
        pendingStart = false
        removeCheckpoint()
        return record
    }

    func refreshElapsed() {
        if let segmentStart = activeSegmentStartedAt {
            elapsedSeconds = accumulatedSeconds + Date().timeIntervalSince(segmentStart)
        } else {
            elapsedSeconds = accumulatedSeconds
        }

        updateLiveActivity()

        // Periodic checkpoint protects the timer even if GPS updates are sparse.
        if isTracking, Date().timeIntervalSince(lastCheckpointAt) >= 5 {
            saveCheckpoint()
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
        announcedKilometer = 0
        distanceMeters = 0
        elapsedSeconds = 0
        accumulatedSeconds = 0
        workoutStartedAt = Date()
        activeSegmentStartedAt = Date()
        isTracking = true
        isPaused = false
        isRecoveredSession = false

        locationManager.allowsBackgroundLocationUpdates = true
        updateLiveActivity(force: true)
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
    }

    private func restoreCheckpointIfAvailable() {
        guard let data = try? Data(contentsOf: checkpointURL),
              let snapshot = try? JSONDecoder().decode(ActiveRunSnapshot.self, from: data) else {
            return
        }

        workoutStartedAt = snapshot.startedAt
        elapsedSeconds = snapshot.elapsedSeconds
        accumulatedSeconds = snapshot.elapsedSeconds
        distanceMeters = snapshot.distanceMeters
        announcedKilometer = Int(distanceMeters / 1000)
        points = snapshot.points
        activeSegmentStartedAt = nil
        isTracking = true
        isPaused = true
        isRecoveredSession = true
    }

    private func saveCheckpoint() {
        guard isTracking, let startedAt = workoutStartedAt else { return }
        let snapshot = ActiveRunSnapshot(
            startedAt: startedAt,
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            points: points
        )

        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: checkpointURL, options: [.atomic])
            lastCheckpointAt = Date()
        } catch {
            errorMessage = "Не удалось сохранить текущую тренировку: \(error.localizedDescription)"
        }
    }

    private func removeCheckpoint() {
        try? FileManager.default.removeItem(at: checkpointURL)
        lastCheckpointAt = .distantPast
    }
}

extension LocationTrackingManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let newPoints = locations.map { RoutePoint(location: $0) }
        Task { @MainActor [weak self] in
            self?.processLocationPoints(newPoints)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        let isTemporaryUnknown = (error as? CLError)?.code == .locationUnknown
        Task { @MainActor [weak self] in
            guard !isTemporaryUnknown else { return }
            self?.errorMessage = "Ошибка GPS: \(message)"
        }
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        guard pendingStart else { return }
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            beginTracking()
        case .denied, .restricted:
            pendingStart = false
            errorMessage = "Нет доступа к геопозиции. Разреши доступ в настройках iPhone."
        default:
            break
        }
    }

    private func processLocationPoints(_ newPoints: [RoutePoint]) {
        guard isTracking, !isPaused else { return }
        var didAddPoint = false

        for point in newPoints.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard point.horizontalAccuracy >= 0,
                  point.horizontalAccuracy <= 50 else { continue }

            let elapsedAtFix: TimeInterval
            if let segmentStart = activeSegmentStartedAt {
                elapsedAtFix = accumulatedSeconds + max(0, point.timestamp.timeIntervalSince(segmentStart))
            } else {
                elapsedAtFix = elapsedSeconds
            }

            var segmentDistance = 0.0
            if let previous = points.last {
                guard point.timestamp > previous.timestamp else { continue }
                let previousLocation = CLLocation(latitude: previous.latitude,
                                                   longitude: previous.longitude)
                let currentLocation = CLLocation(latitude: point.latitude,
                                                  longitude: point.longitude)
                let measuredDistance = currentLocation.distance(from: previousLocation)

                // Skip an implausible GPS jump; the next fix becomes the new distance baseline.
                if measuredDistance < 100 && previous.timestamp >= (activeSegmentStartedAt ?? .distantPast) {
                    segmentDistance = measuredDistance
                    distanceMeters += measuredDistance
                }
            }

            let reached = Int(distanceMeters / 1000)
            if reached > announcedKilometer {
                announcedKilometer = reached
                let beforeDistance = distanceMeters - segmentDistance
                let fraction = segmentDistance > 0 ? min(1, max(0, (Double(reached) * 1000 - beforeDistance) / segmentDistance)) : 1
                let beforeTime = points.last?.elapsedSeconds ?? elapsedAtFix
                voice.announce(kilometer: reached, elapsed: beforeTime + (elapsedAtFix - beforeTime) * fraction)
            }

            points.append(point.withTrackingMetrics(
                elapsedSeconds: elapsedAtFix,
                distanceFromPreviousMeters: segmentDistance
            ))
            didAddPoint = true
        }

        if didAddPoint {
            refreshElapsed()
            saveCheckpoint()
        }
    }
}

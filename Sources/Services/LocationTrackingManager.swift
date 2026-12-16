import Foundation
import CoreLocation

@MainActor
final class LocationTrackingManager: NSObject, ObservableObject {
    static let shared = LocationTrackingManager()
    private let liveActivity = RunLiveActivity()
    private var targetDistance: Double?
    private var waterInterval = 0.0
    private var foodInterval = 0.0
    private var nextWater = Double.infinity
    private var nextFood = Double.infinity
    @Published private(set) var points: [RoutePoint] = []
    @Published private(set) var distanceMeters: Double = 0
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var isTracking = false
    @Published private(set) var isPaused = false
    @Published private(set) var isRecoveredSession = false
    @Published var errorMessage: String?

    private let voice = KilometerVoice()
    private var announcedKilometer = 0
    private var rejectedFix: RoutePoint?
    private var workoutID = UUID()
    private var activePlan = IntervalPlan()
    private var lastStage = -1
    private var lastPacePrompt = -60.0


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

    func start(targetDistance: Double? = nil) {
        guard !isTracking else { return }
        errorMessage = nil
        self.targetDistance = targetDistance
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

        locationManager.stopUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    func resume() {
        guard isTracking, isPaused else { return }
        guard locationManager.authorizationStatus == .authorizedAlways ||
              locationManager.authorizationStatus == .authorizedWhenInUse else {
            errorMessage = "Нет доступа к геопозиции. Проверь разрешения в настройках iPhone."
            return
        }

        isPaused = false
        rejectedFix = nil
        isRecoveredSession = false
        activeSegmentStartedAt = Date()

        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    func finish(save: (RunRecord) -> Bool) -> RunRecord? {
        guard isTracking else { return nil }
        refreshElapsed()
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false

        let record = RunRecord(
            id: workoutID,
            startedAt: workoutStartedAt ?? Date(),
            duration: elapsedSeconds,
            distanceMeters: distanceMeters,
            points: points
        )

        guard save(record) else {
            accumulatedSeconds = elapsedSeconds
            activeSegmentStartedAt = nil
            isPaused = true
            voice.stop()
            saveCheckpoint()
            updateLiveActivity(force: true)
            return nil
        }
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


        if isTracking && !isPaused {
            updateCoach()
            updateFuelReminders()
        }
        if isTracking { updateLiveActivity() }

        // Periodic checkpoint protects the timer even if GPS updates are sparse.
        if isTracking, Date().timeIntervalSince(lastCheckpointAt) >= 5 {
            saveCheckpoint()
        }
    }

    func currentPaceSecondsPerKilometer() -> Double? {
        let cutoff = Date().addingTimeInterval(-30)
        guard isTracking, !isPaused else { return nil }
        let recent = Array(points.reversed().prefix(while: { $0.timestamp >= cutoff && $0.timestamp >= (activeSegmentStartedAt ?? .distantFuture) }).reversed())
        guard recent.count >= 2,
              let first = recent.first,
              let last = recent.last else { return nil }

        var recentDistance: CLLocationDistance = 0
        for index in 1..<recent.count {
            recentDistance += recent[index].distanceFromPreviousMeters ?? 0
        }

        let seconds = last.timestamp.timeIntervalSince(first.timestamp)
        guard recentDistance >= 15, seconds > 0 else { return nil }

        let pace = seconds / (recentDistance / 1_000)
        guard pace >= 120, pace <= 1_800 else { return nil }
        return pace
    }

    private func updateCoach() {
        if activePlan.enabled {
            let stage = activePlan.stage(at: elapsedSeconds)
            if stage.index != lastStage {
                lastStage = stage.index
                voice.speak(stage.title)
            }
        }
        let target = UserDefaults.standard.integer(forKey: "targetPaceSeconds")
        if target > 0, elapsedSeconds >= 60, elapsedSeconds - lastPacePrompt >= 60, let pace = currentPaceSecondsPerKilometer() {
            let delta = Int(pace.rounded()) - target
            if abs(delta) > 15 {
                lastPacePrompt = elapsedSeconds
                voice.speak(delta > 0 ? "Темп медленнее заданного на \(delta) секунд на километр" : "Темп быстрее заданного на \(-delta) секунд на километр")
            }
        }
    }

    private func updateLiveActivity(force: Bool = false) {
        guard isTracking, let startedAt = workoutStartedAt else { return }
        liveActivity.update(startedAt: startedAt, distance: distanceMeters, elapsed: elapsedSeconds,
                            running: !isPaused, currentPace: currentPaceSecondsPerKilometer(),
                            targetDistance: targetDistance, force: force)
    }

    private func configureFuelReminders() {
        let defaults = UserDefaults.standard
        waterInterval = defaults.bool(forKey: "waterReminderEnabled") ?
            Double(max(1, defaults.object(forKey: "waterReminderMinutes") as? Int ?? 20)) * 60 : 0
        foodInterval = defaults.bool(forKey: "foodReminderEnabled") ?
            Double(max(1, defaults.object(forKey: "foodReminderMinutes") as? Int ?? 40)) * 60 : 0
        nextWater = waterInterval > 0 ? (floor(elapsedSeconds / waterInterval) + 1) * waterInterval : .infinity
        nextFood = foodInterval > 0 ? (floor(elapsedSeconds / foodInterval) + 1) * foodInterval : .infinity
    }

    private func updateFuelReminders() {
        var water = false
        var food = false
        if waterInterval > 0, elapsedSeconds >= nextWater {
            water = true
            nextWater = (floor(elapsedSeconds / waterInterval) + 1) * waterInterval
        }
        if foodInterval > 0, elapsedSeconds >= nextFood {
            food = true
            nextFood = (floor(elapsedSeconds / foodInterval) + 1) * foodInterval
        }
        if water && food { voice.speak("Напоминание о питье и питании.", independent: true) }
        else if water { voice.speak("Напоминание: проверь, не пора ли попить.", independent: true) }
        else if food { voice.speak("Напоминание: не забудь про питание.", independent: true) }
    }

    private func beginTracking() {
        pendingStart = false
        points = []
        workoutID = UUID()
        activePlan = IntervalPlan.load()
        lastStage = -1
        lastPacePrompt = -60
        rejectedFix = nil
        announcedKilometer = 0
        distanceMeters = 0
        elapsedSeconds = 0
        accumulatedSeconds = 0
        workoutStartedAt = Date()
        activeSegmentStartedAt = Date()
        isTracking = true
        isPaused = false
        isRecoveredSession = false
        configureFuelReminders()

        locationManager.allowsBackgroundLocationUpdates = true

        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    private func restoreCheckpointIfAvailable() {
        guard let data = try? Data(contentsOf: checkpointURL),
              let snapshot = try? JSONDecoder().decode(ActiveRunSnapshot.self, from: data) else {
            return
        }

        activePlan = IntervalPlan.load()
        lastStage = -1
        lastPacePrompt = snapshot.elapsedSeconds
        workoutID = snapshot.workoutID ?? UUID()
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
        configureFuelReminders()
    }

    private func saveCheckpoint() {
        guard isTracking, let startedAt = workoutStartedAt else { return }
        let snapshot = ActiveRunSnapshot(
            workoutID: workoutID,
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
                  point.horizontalAccuracy <= 25,
                  point.timestamp <= Date().addingTimeInterval(2),
                  point.timestamp >= (activeSegmentStartedAt ?? .distantPast) else { continue }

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

                let dt = point.timestamp.timeIntervalSince(previous.timestamp)
                if previous.timestamp >= (activeSegmentStartedAt ?? .distantPast) {
                    if measuredDistance / dt > 9 || dt > 30 {
                        if let candidate = rejectedFix {
                            let candidateLocation = CLLocation(latitude: candidate.latitude, longitude: candidate.longitude)
                            let gap = point.timestamp.timeIntervalSince(candidate.timestamp)
                            if gap > 0 && gap <= 15 && currentLocation.distance(from: candidateLocation) / gap <= 9 {
                                rejectedFix = nil
                            } else { rejectedFix = point; continue }
                        } else { rejectedFix = point; continue }
                    } else {
                        rejectedFix = nil
                        guard measuredDistance > max(2, min(5, point.horizontalAccuracy * 0.25)) else { continue }
                        segmentDistance = measuredDistance
                        distanceMeters += measuredDistance
                    }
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
        }
    }
}

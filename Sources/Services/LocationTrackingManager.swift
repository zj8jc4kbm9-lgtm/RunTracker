import Foundation
import CoreLocation
import CoreMotion

@MainActor
final class LocationTrackingManager: NSObject, ObservableObject {
    static let shared = LocationTrackingManager()
    private let liveActivity = RunLiveActivity()
    @Published private(set) var targetDistance: Double?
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
    private var announcedUnit = 0
    private var filter = DistanceFilter()
    @Published private(set) var lastFix: RoutePoint?
    @Published private(set) var motionUnavailable = false
    @Published private(set) var isFinishing = false
    @Published private var trailingGapMeters: Double?
    private var pendingQueries = Set<UUID>()
    var recoveryNote: String? { points.recoveryNote(trailing: trailingGapMeters) }
    private let pedometer = CMPedometer()
    private var useMotion = false
    private let motion = RunningMotion()
    private(set) var plannedPath: [PlannedRouteCoordinate] = []
    @Published private(set) var profile = StrideProfile.load()
    func clearProfile() {
        guard !isTracking else { return }
        profile = StrideProfile()
        profile.save()
    }
    private var calibrationStart = 0
    private var calibrationPending = false
    private var segmentID = UUID()

    var signalLost: Bool {
        guard isTracking, !isPaused, let start = activeSegmentStartedAt else { return false }
        // A fresh but unusable fix can update the accuracy indicator without
        // advancing the recorded route. Measure outages against accepted fixes.
        let date = max(start, points.last?.timestamp ?? start)
        return Date().timeIntervalSince(date) > DistanceFilter.gapSeconds
    }
    private var workoutID = UUID()
    @Published private(set) var activePlan = IntervalPlan()
    @Published private(set) var intervalStage: IntervalPlan.Stage?
    private var intervalProgress = IntervalPlan.Progress()
    private var lastStage = -1
    private var warnedStage = -1
    private var lastPacePrompt = -60.0


    private let locationManager = CLLocationManager()
    private var pendingStart = false
    private var checkpointBlocked = false
    @Published private(set) var coachWorkout: CoachWorkout?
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
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        restoreCheckpointIfAvailable()
    }

    func start(targetDistance: Double? = nil, path: [PlannedRouteCoordinate] = [], workout: CoachWorkout? = nil) {
        guard !isTracking, !pendingStart else { return }
        errorMessage = nil
        if checkpointBlocked {
            restoreCheckpointIfAvailable()
            guard !isTracking, !checkpointBlocked else { return }
        }
        coachWorkout = workout
        self.targetDistance = targetDistance
        plannedPath = path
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

    func stopSpeech() { voice.stop() }

    func announceCountdown(_ number: Int) {
        guard !isTracking, (1...3).contains(number) else { return }
        voice.event(["", "Один", "Два", "Три"][number])
    }

    func pause() {
        guard isTracking, !isPaused else { return }
        refreshElapsed()
        if let segment = activeSegmentStartedAt {
            checkEdgeGap(segment: segment, lastFix: points.last?.timestamp, end: Date())
        }
        accumulatedSeconds = elapsedSeconds
        activeSegmentStartedAt = nil
        isPaused = true
        motion.stop()
        voice.stop()
        if !isFinishing { voice.event("Тренировка приостановлена.") }

        locationManager.stopUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    func resume() {
        guard isTracking, isPaused, !isFinishing else { return }
        guard locationManager.authorizationStatus == .authorizedAlways ||
              locationManager.authorizationStatus == .authorizedWhenInUse else {
            errorMessage = "Нет доступа к геопозиции. Проверь разрешения в настройках iPhone."
            return
        }

        isPaused = false
        voice.event("Продолжаем тренировку.")
        resetSegment()
        isRecoveredSession = false
        activeSegmentStartedAt = Date()

        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    func finish(shoe: RunningShoe? = nil, save: @MainActor (RunRecord) async -> Bool) async -> RunRecord? {
        guard isTracking, !isFinishing else { return nil }
        isFinishing = true
        defer { isFinishing = false }
        if !isPaused { pause() }
        // Give in-flight Core Motion requests a bounded chance to complete.
        for _ in 0..<100 {
            if pendingQueries.isEmpty { break }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
        locationManager.allowsBackgroundLocationUpdates = false

        // Freeze the input before moving geometry work off the UI thread.
        pendingQueries.removeAll()
        let captured = points
        let plan = plannedPath
        let (refined, paths) = await Task.detached(priority: .userInitiated) {
            (RunRefinement.refine(captured), EstimatedPath.matches(points: captured, plan: plan))
        }.value
        let record = RunRecord(
            id: workoutID,
            startedAt: workoutStartedAt ?? Date(),
            duration: elapsedSeconds,
            distanceMeters: max(0, distanceMeters + refined.adjustment),
            points: refined.points,
            trailingGapMeters: trailingGapMeters,
            refinementMeters: refined.adjustment,
            estimatedPaths: paths.isEmpty ? nil : paths,
            shoe: shoe
        )

        guard await save(record) else {
            accumulatedSeconds = elapsedSeconds
            activeSegmentStartedAt = nil
            isPaused = true
            voice.stop()
            saveCheckpoint()
            updateLiveActivity(force: true)
            return nil
        }
        voice.finish(record)
        distanceMeters = record.distanceMeters
        points = record.points
        plannedPath = []
        liveActivity.end(distance: distanceMeters, elapsed: elapsedSeconds)

        isTracking = false
        isPaused = false
        isRecoveredSession = false
        activeSegmentStartedAt = nil
        pendingStart = false
        removeCheckpoint()
        clearFinishedRun()
        return record
    }

    func reconcileHistory(_ runs: [RunRecord]) {
        guard isRecoveredSession, runs.contains(where: { $0.id == workoutID }) else { return }
        // The app could have exited between saving history and removing the checkpoint.
        liveActivity.end(distance: distanceMeters, elapsed: elapsedSeconds)
        isTracking = false
        isPaused = false
        isRecoveredSession = false
        removeCheckpoint()
        clearFinishedRun()
    }

    private func clearFinishedRun() {
        points = []
        lastFix = nil
        distanceMeters = 0
        accumulatedSeconds = 0
        elapsedSeconds = 0
        targetDistance = nil
        plannedPath = []
        coachWorkout = nil
        trailingGapMeters = nil
        workoutStartedAt = nil
        motionUnavailable = false
    }

    func refreshElapsed() {
        if let segmentStart = activeSegmentStartedAt {
            elapsedSeconds = max(elapsedSeconds, accumulatedSeconds + Date().timeIntervalSince(segmentStart))
        } else {
            elapsedSeconds = accumulatedSeconds
        }


        if isTracking && !isPaused {
            updateCoach()
            updateFuelReminders()
        }
        if isTracking { updateLiveActivity() }

        // Periodic checkpoint protects the timer even if GPS updates are sparse.
        if isTracking, !isPaused, Date().timeIntervalSince(lastCheckpointAt) >= 5 {
            saveCheckpoint()
        }
    }

    func currentPaceSecondsPerKilometer() -> Double? {
        guard isTracking, !isPaused, let start = activeSegmentStartedAt else { return nil }
        return DistanceFilter.livePace(points, since: start, now: Date())
    }

    @discardableResult
    private func refreshStage() -> IntervalPlan.Stage {
        let stage = intervalProgress.update(activePlan, elapsed: elapsedSeconds, meters: distanceMeters, points: points)
        if stage != intervalStage { intervalStage = stage }
        return stage
    }

    private func updateCoach() {
        if activePlan.enabled {
            let stage = refreshStage()
            if stage.index != lastStage {
                lastStage = stage.index
                voice.interval(stage)
            } else if !stage.byDistance, stage.remaining == 10, stage.target >= 20, warnedStage != stage.index {
                warnedStage = stage.index
                var preview = intervalProgress
                let next = preview.update(activePlan, elapsed: elapsedSeconds + 10, meters: distanceMeters, points: points)
                if next.target > 0 { voice.interval(next, warning: true) }
            }
            return
        }
        let target = UserDefaults.standard.integer(forKey: "targetPaceSeconds")
        if target > 0, elapsedSeconds >= 60, elapsedSeconds - lastPacePrompt >= 60, let pace = currentPaceSecondsPerKilometer() {
            let delta = Int(pace.rounded()) - target
            if abs(delta) > 15 {
                lastPacePrompt = elapsedSeconds
                let unit = RunVoiceBank.form(abs(delta), ["секунда", "секунды", "секунд"])
                let direction = delta > 0 ? "медленнее" : "быстрее"
                voice.speak("Темп \(direction) заданного на \(abs(delta)) \(unit) на километр")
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
        if water && food { voice.speak("Напоминание о питье и питании.") }
        else if water { voice.speak("Напоминание: проверь, не пора ли попить.") }
        else if food { voice.speak("Напоминание: не забудь про питание.") }
    }

    private func beginTracking() {
        pendingStart = false
        points = []
        pendingQueries.removeAll()
        trailingGapMeters = nil
        workoutID = UUID()
        activePlan = coachWorkout?.intervals ?? IntervalPlan.load()
        intervalProgress = IntervalPlan.Progress()
        intervalStage = nil
        lastStage = -1
        warnedStage = -1
        lastPacePrompt = -60
        resetSegment()
        announcedUnit = 0
        distanceMeters = 0
        elapsedSeconds = 0
        accumulatedSeconds = 0
        workoutStartedAt = Date()
        activeSegmentStartedAt = Date()
        isTracking = true
        isPaused = false
        isRecoveredSession = false
        configureFuelReminders()
        if activePlan.enabled { refreshStage() }
        voice.event("Тренировка началась.")

        locationManager.allowsBackgroundLocationUpdates = true

        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        saveCheckpoint()
        updateLiveActivity(force: true)
    }

    private func restoreCheckpointIfAvailable() {
        let snapshot: ActiveRunSnapshot
        do {
            checkpointBlocked = false
            guard let saved = try RunFiles.checkpoint(at: checkpointURL) else { return }
            snapshot = saved
        } catch {
            if (error is DecodingError || (error as? CocoaError)?.code == .fileReadCorruptFile),
               let copy = try? RunFiles.preserveDamagedCheckpoint(at: checkpointURL) {
                errorMessage = "Запись незавершённой тренировки повреждена. Исходный файл сохранён отдельно под именем " + copy.lastPathComponent
            } else {
                checkpointBlocked = true
                errorMessage = "Не удалось открыть незавершённую тренировку. Разблокируй iPhone и повтори запуск."
            }
            return
        }
        coachWorkout = snapshot.coachWorkout
        activePlan = snapshot.intervalPlan ?? IntervalPlan.load()
        intervalProgress = snapshot.intervalProgress ?? IntervalPlan.Progress()
        targetDistance = snapshot.targetDistance
        lastStage = -1
        warnedStage = -1
        lastPacePrompt = snapshot.elapsedSeconds
        workoutID = snapshot.workoutID ?? UUID()
        workoutStartedAt = snapshot.startedAt
        elapsedSeconds = snapshot.elapsedSeconds
        accumulatedSeconds = snapshot.elapsedSeconds
        distanceMeters = snapshot.distanceMeters
        announcedUnit = Int(distanceMeters / RunUnits.current.meters)
        points = snapshot.points
        if activePlan.enabled { refreshStage() }
        trailingGapMeters = snapshot.trailingGapMeters
        plannedPath = snapshot.plannedPath ?? []
        activeSegmentStartedAt = nil
        isTracking = true
        isPaused = true
        isRecoveredSession = true
        configureFuelReminders()
    }

    func saveCheckpoint() {
        guard isTracking, !checkpointBlocked, let startedAt = workoutStartedAt else { return }
        let snapshot = ActiveRunSnapshot(
            workoutID: workoutID,
            startedAt: startedAt,
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            points: points,
            trailingGapMeters: trailingGapMeters,
            plannedPath: plannedPath.isEmpty ? nil : plannedPath,
            targetDistance: targetDistance,
            intervalPlan: activePlan,
            intervalProgress: activePlan.enabled ? intervalProgress : nil,
            coachWorkout: coachWorkout
        )

        do {
            try RunFiles.write(snapshot, to: checkpointURL)
            lastCheckpointAt = Date()
        } catch {
            lastCheckpointAt = Date()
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
        guard isTracking, !isPaused, !isFinishing else { return }
        var didAddPoint = false

        guard let start = activeSegmentStartedAt else { return }
        let now = Date()
        for point in newPoints.sorted(by: { $0.timestamp < $1.timestamp }) {
            if point.timestamp >= start, point.timestamp <= now.addingTimeInterval(2),
               point.timestamp > (lastFix?.timestamp ?? .distantPast),
               point.horizontalAccuracy.isFinite, point.horizontalAccuracy >= 0,
               CLLocationCoordinate2DIsValid(point.coordinate) {
                lastFix = point
            }
            guard var accepted = filter.accept(point, since: start, elapsed: accumulatedSeconds,
                                               now: now, resuming: !points.isEmpty,
                                               motion: motion.evidence, profile: profile) else { continue }
            let previous = points.last
            let startsSegment = previous == nil || accepted.source == .resume
            if startsSegment {
                checkEdgeGap(segment: start, lastFix: nil, end: accepted.timestamp)
                if let trailingGapMeters {
                    // Carry an earlier paused segment into the new boundary.
                    // It is already part of distanceMeters.
                    accepted.distanceFromPreviousMeters = trailingGapMeters
                    accepted.source = trailingGapMeters > 0 ? .steps : .missing
                    self.trailingGapMeters = nil
                }
            }
            let segmentDistance = startsSegment
                ? 0 : (accepted.distanceFromPreviousMeters ?? 0)
            let elapsedAtFix = accepted.elapsedSeconds ?? elapsedSeconds
            distanceMeters += segmentDistance
            let reached = Int(distanceMeters / RunUnits.current.meters)
            if reached > announcedUnit {
                announcedUnit = reached
                let beforeDistance = distanceMeters - segmentDistance
                let fraction = segmentDistance > 0 ? min(1, max(0, (Double(reached) * RunUnits.current.meters - beforeDistance) / segmentDistance)) : 1
                let beforeTime = previous?.elapsedSeconds ?? elapsedAtFix
                voice.announce(unit: reached, elapsed: beforeTime + (elapsedAtFix - beforeTime) * fraction)
            }
            points.append(accepted)
            if accepted.source != nil {
                calibrationStart = points.count - 1
                if !startsSegment, let previous {
                    recoverGap(from: previous.timestamp, to: accepted.timestamp, index: points.count - 1, edge: false)
                }
            } else if useMotion, let previous,
                      accepted.timestamp.timeIntervalSince(previous.timestamp) >= DistanceFilter.edgeSeconds {
                calibrationStart = points.count - 1
                recoverGap(from: previous.timestamp, to: accepted.timestamp, index: points.count - 1, edge: false)
            } else if useMotion && !calibrationPending && points.count - calibrationStart >= 30 {
                calibrateStride()
            }
            didAddPoint = true
        }
        if didAddPoint { refreshElapsed() }
    }

    private func resetSegment() {
        segmentID = UUID()
        filter = DistanceFilter()
        lastFix = nil
        calibrationStart = points.count
        calibrationPending = false
        let enabled = UserDefaults.standard.object(forKey: "stepRecovery") as? Bool ?? (CMPedometer.authorizationStatus() == .authorized)
        useMotion = enabled && CMPedometer.isStepCountingAvailable() && CMPedometer.authorizationStatus() == .authorized
        motionUnavailable = enabled && !useMotion
        if useMotion { motion.start() } else { motion.stop() }
    }

    private func calibrateStride() {
        guard let last = points.last else { return }
        let first = points[calibrationStart]
        guard last.timestamp.timeIntervalSince(first.timestamp) >= 60 else { return }
        let window = points[calibrationStart...]
        calibrationStart = points.count - 1
        guard let sample = StrideProfile.calibration(window) else { return }
        let id = segmentID
        calibrationPending = true
        pedometer.queryPedometerData(from: first.timestamp, to: last.timestamp) { [weak self] data, error in
            let steps = data?.numberOfSteps.intValue ?? 0
            let failed = error != nil || (data.map {
                !DistanceFilter.covers(from: first.timestamp, to: last.timestamp, sampleStart: $0.startDate, sampleEnd: $0.endDate)
            } ?? true)
            Task { @MainActor in
                guard let self, self.segmentID == id else { return }
                self.calibrationPending = false
                guard self.isTracking, !failed else { return }
                if self.profile.learn(steps: steps, meters: sample.meters, seconds: sample.seconds) {
                    self.profile.save()
                }
            }
        }
    }

    // There may be no coordinate at the start, pause or finish. Keep the
    // estimate separately until a real fix exists, never invent a GPX point.
    private func checkEdgeGap(segment: Date, lastFix: Date?, end: Date) {
        guard let from = DistanceFilter.unrecordedStart(segment: segment, lastFix: lastFix, end: end, withSteps: useMotion) else { return }
        // A short quiet tail is common at a stop. Do not flag it as signal loss.
        if end.timeIntervalSince(from) > DistanceFilter.gapSeconds && trailingGapMeters == nil { trailingGapMeters = 0 }
        recoverGap(from: from, to: end, index: points.count, edge: true)
    }

    private func recoverGap(from: Date, to: Date, index: Int, edge: Bool, retry: Bool = true) {
        let duration = to.timeIntervalSince(from)
        guard useMotion, duration >= (edge ? DistanceFilter.startSeconds : DistanceFilter.edgeSeconds) else { return }
        let id = workoutID
        let query = UUID()
        pendingQueries.insert(query)
        let calibrated = profile
        pedometer.queryPedometerData(from: from, to: to) { [weak self] data, error in
            let complete = data.map {
                DistanceFilter.covers(from: from, to: to, sampleStart: $0.startDate, sampleEnd: $0.endDate)
            } ?? false
            let steps = error == nil && complete ? data?.numberOfSteps.intValue : nil
            let meters = data?.distance?.doubleValue
            Task { @MainActor in
                guard let self, self.isTracking, self.workoutID == id,
                      self.pendingQueries.remove(query) != nil else { return }
                guard let steps else {
                    // A batch can arrive just before the pedometer has caught up.
                    // Keep the finish barrier active and retry the same interval once.
                    if retry {
                        self.pendingQueries.insert(query)
                        try? await Task.sleep(for: .milliseconds(500))
                        guard self.isTracking, self.workoutID == id,
                              self.pendingQueries.remove(query) != nil else { return }
                        self.recoverGap(from: from, to: to, index: index, edge: edge, retry: false)
                    } else if CMPedometer.authorizationStatus() != .authorized {
                        self.motionUnavailable = true
                    }
                    return
                }
                self.motionUnavailable = false
                let estimate: Double
                if !edge && duration <= DistanceFilter.gapSeconds {
                    guard index > 0, self.points.indices.contains(index),
                          let correction = calibrated.shortCorrection(from: self.points[index - 1],
                              to: self.points[index], steps: steps, sensorMeters: meters) else { return }
                    estimate = correction
                } else {
                    guard let recovered = calibrated.gapEstimate(steps: steps, sensorMeters: meters,
                                                                 seconds: duration, edge: edge) else { return }
                    estimate = recovered
                }
                if edge && index == self.points.count {
                    self.trailingGapMeters = (self.trailingGapMeters ?? 0) + estimate
                    self.distanceMeters += estimate
                } else {
                    guard self.points.indices.contains(index) else { return }
                    let prior = self.points[index].distanceFromPreviousMeters ?? 0
                    // Late pedometer batches sometimes cover just part of a gap.
                    if !edge && self.points[index].source == .straight {
                        let uncertainty = self.points[index].horizontalAccuracy +
                            (index > 0 ? self.points[index - 1].horizontalAccuracy : 0)
                        guard estimate + uncertainty >= 0.9 * prior else { return }
                    }
                    // A normal recovery replaces the provisional straight line.
                    // Edge queries cover separate, disjoint active periods.
                    let replacement = edge ? prior + estimate : estimate
                    self.distanceMeters = max(0, self.distanceMeters + replacement - prior)
                    self.points[index].distanceFromPreviousMeters = replacement
                    self.points[index].source = .steps
                }
                if self.activePlan.enabled {
                    self.intervalProgress.invalidateDistance()
                    if self.isPaused { self.refreshStage() }
                    else { self.updateCoach() }
                }
                let reached = Int(self.distanceMeters / RunUnits.current.meters)
                if reached > self.announcedUnit && !self.isPaused {
                    self.voice.announce(unit: reached, elapsed: self.elapsedSeconds)
                }
                self.announcedUnit = max(self.announcedUnit, reached)
                self.saveCheckpoint()
                self.updateLiveActivity(force: true)
            }
        }
    }
}

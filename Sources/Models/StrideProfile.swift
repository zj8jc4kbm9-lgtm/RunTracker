import Foundation

// Only short summaries are persisted. No timestamps, coordinates or raw motion samples.
struct StrideProfile: Codable, Sendable {
    static let key = "runTracker.stride.v1"
    private struct Sample: Codable, Sendable {
        let cadence: Double
        let speed: Double
        var length: Double { speed / cadence }
    }

    private var samples: [Sample] = []
    var count: Int { samples.count }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return stored
    }

    func save() {
        if samples.isEmpty { UserDefaults.standard.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    // Reject stops, variable pace, gaps, uncertain speed and missed fixes.
    static func calibration(_ points: ArraySlice<RoutePoint>) -> (meters: Double, seconds: Double)? {
        guard let first = points.first, let last = points.last, points.count >= 25,
              first.horizontalAccuracy <= 10 else { return nil }
        let seconds = last.timestamp.timeIntervalSince(first.timestamp)
        guard (45...100).contains(seconds) else { return nil }
        var previous = first
        var meters = 0.0, integrated = 0.0, squares = 0.0
        for p in points.dropFirst() {
            let dt = p.timestamp.timeIntervalSince(previous.timestamp)
            guard p.source == nil, dt > 0, dt <= 3.5,
                  p.horizontalAccuracy <= 10, (p.speedAccuracy ?? 99) <= 0.8,
                  let speed = p.speed, (0.9...6.5).contains(speed),
                  let delta = p.distanceFromPreviousMeters, delta > 0 else { return nil }
            meters += delta
            integrated += speed * dt
            squares += speed * speed * dt
            previous = p
        }
        let mean = integrated / seconds
        guard meters >= 60, abs(integrated - meters) <= 0.08 * meters,
              sqrt(max(0, squares / seconds - mean * mean)) < mean * 0.16 else { return nil }
        return (meters, seconds)
    }

    @discardableResult
    mutating func learn(steps: Int, meters: Double, seconds: Double) -> Bool {
        guard steps >= 45, (45...100).contains(seconds), meters.isFinite else { return false }
        let sample = Sample(cadence: Double(steps) / seconds, speed: meters / seconds)
        guard (1.1...4.1).contains(sample.cadence), (0.9...6.5).contains(sample.speed),
              (0.35...2.2).contains(sample.length) else { return false }
        if let prior = length(cadence: sample.cadence, speedHint: sample.speed),
           abs(prior - sample.length) > prior * 0.25 { return false }
        // Keep slower workouts represented even during a long block of fast runs.
        let inBand = samples.indices.filter { abs(samples[$0].speed - sample.speed) < 0.35 }
        if inBand.count >= 10, let first = inBand.first { samples.remove(at: first) }
        samples.append(sample)
        if samples.count > 60 { samples.removeFirst() }
        return true
    }

    // A single short GPS stretch must never define the stride on future runs.
    func length(cadence: Double, speedHint: Double?) -> Double? {
        guard (1.1...4.1).contains(cadence) else { return nil }
        let matches = samples.filter { sample in
            guard abs(sample.cadence - cadence) <= 0.24 else { return false }
            if let hint = speedHint, hint > 0 {
                return abs(sample.speed - hint) <= max(0.45, hint * 0.21)
            }
            return true
        }.map(\.length).sorted()
        guard matches.count >= 3 else { return nil }
        let median = matches[matches.count / 2]
        let spread = matches[3 * matches.count / 4] - matches[matches.count / 4]
        return spread < median * 0.16 ? median : nil
    }

    // A bend can make the distance between two fixes shorter than the path.
    // Replace the chord only when independent motion evidence agrees.
    func shortCorrection(from: RoutePoint, to: RoutePoint, steps: Int, sensorMeters: Double?) -> Double? {
        let dt = to.timestamp.timeIntervalSince(from.timestamp)
        guard (DistanceFilter.edgeSeconds...DistanceFilter.gapSeconds).contains(dt),
              to.source == nil || to.source == .missing,
              let original = to.distanceFromPreviousMeters,
              let sensor = DistanceFilter.stepEstimate(steps: steps, sensorMeters: sensorMeters,
                                                       stride: nil, seconds: dt),
              steps >= 8, (1.1...4.1).contains(Double(steps) / dt),
              sensor / dt <= 6.5 else { return nil }
        let stride = length(cadence: Double(steps) / dt, speedHint: sensor / dt)
        let calibrated = stride.map { $0 * Double(steps) }
        let agreesWithProfile = calibrated.map { abs($0 - sensor) <= sensor * 0.12 } ?? false
        let reliableSpeeds = (from.speedAccuracy ?? 10) <= 0.6 && (to.speedAccuracy ?? 10) <= 0.6
        if reliableSpeeds, let a = from.speed, let b = to.speed {
            guard min(a, b) >= 0.8, abs(a - b) <= 1.2,
                  abs((a + b) * dt / 2 - sensor) <= sensor * 0.18 else { return nil }
        } else if !agreesWithProfile { return nil }
        let estimate = agreesWithProfile ? (calibrated ?? sensor) : sensor
        guard estimate / dt <= 6.5,
              estimate - original >= max(3, original * 0.12),
              original > 0 || agreesWithProfile else { return nil }
        return estimate
    }

    func gapEstimate(steps: Int, sensorMeters: Double?, seconds: Double, edge: Bool = false) -> Double? {
        let short = seconds <= DistanceFilter.gapSeconds
        if short {
            guard edge, seconds >= DistanceFilter.startSeconds, steps >= 8,
                  (1.1...4.1).contains(Double(steps) / seconds) else { return nil }
        }
        let sensor = DistanceFilter.stepEstimate(steps: steps, sensorMeters: sensorMeters,
                                                 stride: nil, seconds: seconds)
        if short, let sensor, sensor / seconds > 6.5 { return nil }
        let hint = sensor.map { $0 / seconds }
        let stride = length(cadence: Double(steps) / seconds, speedHint: hint)
        // Below six seconds a single step changes the estimate considerably.
        // Require the phone and the learned gait to agree before counting it.
        if seconds < DistanceFilter.edgeSeconds {
            guard let sensor, let stride, abs(sensor - stride * Double(steps)) <= sensor * 0.12 else { return nil }
        }
        if let stride, let calibrated = DistanceFilter.stepEstimate(steps: steps, sensorMeters: nil,
                                                                    stride: stride, seconds: seconds) {
            if let sensor, abs(sensor - calibrated) > 0.25 * sensor { return sensor }
            return calibrated
        }
        return sensor
    }
}

// Short-lived, timestamped evidence. Device rotation alone is never a route heading.
struct MotionEvidence {
    var quietSince: Date?
    var sampleTime: Date?
    var cadence: Double?
    var cadenceTime: Date?
    var speedHint: Double?

    mutating func observe(acceleration: Double, rotation: Double, at time: Date) {
        if let sampleTime, time <= sampleTime { return }
        if time.timeIntervalSince(sampleTime ?? .distantPast) > 0.4 { quietSince = nil }
        sampleTime = time
        if acceleration < 0.045 && rotation < 0.14 {
            if quietSince == nil { quietSince = time }
        } else {
            quietSince = nil
        }
    }

    func stationary(at time: Date) -> Bool {
        guard let sampleTime, let quietSince, abs(time.timeIntervalSince(sampleTime)) <= 0.7 else { return false }
        return time.timeIntervalSince(quietSince) >= 1.8
    }

    func walkingSpeed(at time: Date, using profile: StrideProfile) -> Double? {
        guard let cadenceTime, abs(time.timeIntervalSince(cadenceTime)) <= 3,
              let cadence, !stationary(at: time),
              let stride = profile.length(cadence: cadence, speedHint: speedHint) else { return nil }
        return cadence * stride
    }
}

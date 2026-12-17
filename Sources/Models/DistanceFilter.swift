import Foundation
import CoreLocation

extension Array where Element == RoutePoint {
    func recoveryNote(trailing: Double? = nil) -> String? {
        var steps = trailing ?? 0, straight = 0.0, gaps = trailing == 0 ? 1 : 0
        for p in self {
            switch p.source {
            case .steps: steps += p.distanceFromPreviousMeters ?? 0
            case .straight: straight += p.distanceFromPreviousMeters ?? 0
            case .missing: gaps += 1
            default: break
            }
        }
        var notes: [String] = []
        if steps > 0 { notes.append(String(format: "По шагомеру ≈ %.0f м", steps)) }
        if straight > 0 { notes.append(String(format: "По прямой ≈ %.0f м", straight)) }
        if gaps > 0 { notes.append("Пропуски GPS без оценки: \(gaps)") }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    var recordedLines: [[CLLocationCoordinate2D]] {
        var lines: [[CLLocationCoordinate2D]] = []
        var line: [CLLocationCoordinate2D] = []
        for point in self {
            if point.source != nil {
                if line.count > 1 { lines.append(line) }
                line = []
            }
            line.append(point.coordinate)
        }
        if line.count > 1 { lines.append(line) }
        return lines
    }
}

struct DistanceFilter {
    static let maxAccuracy = 25.0
    static let gapSeconds = 12.0
    // At the start and end there is no GPS segment to double count.
    static let edgeSeconds = 6.0
    static let startSeconds = 4.0

    static func covers(from: Date, to: Date, sampleStart: Date, sampleEnd: Date) -> Bool {
        let duration = to.timeIntervalSince(from)
        guard duration > 0, sampleEnd > sampleStart else { return false }
        let tolerance = min(1.5, duration * 0.08)
        return abs(sampleStart.timeIntervalSince(from)) <= tolerance &&
            abs(sampleEnd.timeIntervalSince(to)) <= tolerance
    }
    static let readyAge = 4.0
    private var candidate: RoutePoint?
    private var last: RoutePoint?
    private var lastSeen: Date?
    private var velocity: Double?
    private var variance = 1.0

    static func usable(_ point: RoutePoint) -> Bool {
        CLLocationCoordinate2DIsValid(point.coordinate) &&
            (0...maxAccuracy).contains(point.horizontalAccuracy)
    }

    // Readiness is an indicator, never a gate on the start button.
    static func stableStart(_ fixes: [RoutePoint], now: Date) -> Bool {
        guard fixes.count == 3, let first = fixes.first, let last = fixes.last,
              last.timestamp.timeIntervalSince(first.timestamp) >= 1.5,
              (-2...readyAge).contains(now.timeIntervalSince(last.timestamp)),
              fixes.allSatisfy({ usable($0) && $0.horizontalAccuracy <= 10 }) else { return false }
        for (a, b) in zip(fixes, fixes.dropFirst()) {
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            guard dt > 0, dt <= readyAge else { return false }
            let speed = (b.speedAccuracy ?? 10) <= 1 ? min(8, b.speed ?? 0) : 3
            let drift = CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            guard drift <= max(5, 0.8 * max(a.horizontalAccuracy, b.horizontalAccuracy)) + speed * dt else { return false }
        }
        return true
    }

    // Use a shorter window on clean GPS, and never reach across a pause or outage.
    static func livePace(_ points: [RoutePoint], since start: Date, now: Date) -> Double? {
        guard let last = points.last, last.timestamp >= start,
              (-2...readyAge).contains(now.timeIntervalSince(last.timestamp)) else { return nil }
        var distance = 0.0, seconds = 0.0
        var clean = true
        for i in points.indices.dropFirst().reversed() {
            let a = points[i - 1], b = points[i]
            let dt = b.timestamp.timeIntervalSince(a.timestamp)
            guard a.timestamp >= start, b.source == nil, dt > 0, dt <= 6,
                  let meters = b.distanceFromPreviousMeters else { break }
            clean = clean && max(a.horizontalAccuracy, b.horizontalAccuracy) <= 10 && dt <= 3
            seconds += dt
            distance += meters
            if (seconds >= (clean ? 10 : 20) && distance >= 15) || seconds >= 30 { break }
        }
        guard seconds >= 5, distance >= 15 else { return nil }
        let pace = 1000 * seconds / distance
        return (120...1800).contains(pace) ? pace : nil
    }

    private func separation(_ a: RoutePoint, _ b: RoutePoint) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    // Compare uncertainty in metres over the same time interval. No heading
    // extrapolation: a real corner should survive even with excellent speed data.
    private mutating func filteredDistance(_ meters: Double, dt: Double, previous: RoutePoint,
                                           point: RoutePoint, stepSpeed: Double?) -> Double {
        let quality = max(previous.horizontalAccuracy, point.horizontalAccuracy)
        guard dt >= 0.25, dt <= 6 else { velocity = nil; return meters }
        let positionSigma = max(0.45, quality * 0.32)
        var predictedMeters: Double?
        var sigma = Double.infinity
        if let speed = point.speed, let error = point.speedAccuracy,
           (0.6...8).contains(speed), (0...1.5).contains(error) {
            let prediction = velocity ?? speed
            let prior = variance + 0.8 * dt
            let gain = prior / (prior + max(0.04, error * error))
            let estimate = prediction + gain * (speed - prediction)
            variance = (1 - gain) * prior
            velocity = estimate
            let startSpeed = (previous.speedAccuracy ?? 10) <= 1 ? previous.speed ?? speed : speed
            if abs(startSpeed - speed) < 1.8 && abs(prediction - speed) < 1.8 {
                predictedMeters = dt * (estimate + startSpeed) / 2
                sigma = (max(0.2, error) + 0.35 * abs(startSpeed - speed)) * dt
            }
        } else {
            velocity = nil
        }
        // Cadence is useful under tree cover or between buildings. Never add
        // step distance on top of a GPS segment, or trust a stale step rate.
        if quality >= 8, let stepSpeed, (0.6...6.5).contains(stepSpeed) {
            let stepMeters = stepSpeed * dt
            let stepSigma = max(0.45, stepSpeed * 0.18) * dt
            if let predicted = predictedMeters {
                if abs(predicted - stepMeters) <= 0.25 * predicted {
                    let share = min(0.4, sigma * sigma / (sigma * sigma + stepSigma * stepSigma))
                    predictedMeters = predicted + share * (stepMeters - predicted)
                }
            } else if abs(stepMeters - meters) <= max(positionSigma * 2, stepMeters * 0.45) {
                predictedMeters = stepMeters
                sigma = stepSigma
            }
        }
        guard let predicted = predictedMeters else { return meters }
        // A bad speed reading over multiple seconds must not override a clear displacement.
        let discrepancy = abs(predicted - meters)
        if discrepancy > max(2 * positionSigma, 2 * sigma, 1.5) && quality <= 6 { return meters }
        let weight = positionSigma * positionSigma / (positionSigma * positionSigma + sigma * sigma)
        return meters + weight * (predicted - meters)
    }

    mutating func accept(_ point: RoutePoint, since start: Date, elapsed: Double,
                         now: Date, resuming: Bool, motion: MotionEvidence = MotionEvidence(),
                         profile: StrideProfile = StrideProfile()) -> RoutePoint? {
        guard Self.usable(point), point.timestamp >= start,
              point.timestamp <= now.addingTimeInterval(2),
              point.timestamp > (lastSeen ?? .distantPast) else { return nil }
        lastSeen = point.timestamp
        func result(_ distance: Double, _ source: SegmentSource?) -> RoutePoint {
            point.withTrackingMetrics(elapsedSeconds: elapsed + point.timestamp.timeIntervalSince(start),
                                      distanceFromPreviousMeters: distance, source: source)
        }
        guard let previous = last else {
            last = point
            return result(0, resuming ? .resume : nil)
        }
        let dt = point.timestamp.timeIntervalSince(previous.timestamp)
        let meters = separation(previous, point)
        let error = max(previous.horizontalAccuracy, point.horizontalAccuracy)
        let stepSpeed = motion.walkingSpeed(at: point.timestamp, using: profile)
        let speedReliable = point.speed != nil && (point.speedAccuracy ?? 10) <= 1
        let stillDevice = motion.stationary(at: point.timestamp)
        let stopped = (speedReliable && (point.speed ?? 10) < 0.45) ||
            (stillDevice && (!speedReliable || (point.speed ?? 10) < 0.9))
        // A reliable stop can be the endpoint of a real deceleration.
        // Count only a short, well-resolved approach consistent with both speeds.
        if stopped, dt >= 1, dt <= 5, error <= 6, speedReliable,
           let before = previous.speed, let after = point.speed,
           (1...7).contains(before), after < 0.45,
           (previous.speedAccuracy ?? 10) <= 0.5, (point.speedAccuracy ?? 10) <= 0.5,
           meters >= max(2, error) {
            let approach = (before + after) * dt / 2
            if abs(meters - approach) <= max(0.75, approach * 0.25) {
                last = point
                candidate = nil
                velocity = nil
                return result(meters, nil)
            }
        }
        if stopped && dt <= Self.gapSeconds && meters <= max(10, error * 1.5) {
            candidate = nil
            velocity = nil
            guard dt >= 5 else { return nil }
            last = point
            return result(0, nil)
        }
        let uncertainJump = meters > max(9 * dt, 3) ||
            (point.speedAccuracy ?? 10) <= 1 && meters > (point.speed ?? 9) * dt + max(6, error * 0.75)
        if dt > Self.gapSeconds || uncertainJump {
            // Require a second fix near the new position. A single spike cannot
            // become the next origin or contribute distance.
            guard let probe = candidate,
                  point.timestamp.timeIntervalSince(probe.timestamp) <= Self.gapSeconds,
                  separation(probe, point) <= max(4, 9 * point.timestamp.timeIntervalSince(probe.timestamp))
            else { candidate = point; return nil }
            last = point
            candidate = nil
            velocity = nil
            let plausible = dt > Self.gapSeconds && dt <= 180 && meters <= dt * 7 &&
                meters > max(5, error) && !stopped && error <= 15
            return plausible ? result(meters, .straight) : result(0, .missing)
        }
        candidate = nil
        let moving = ((point.speed ?? 0) >= 0.6 && speedReliable) || stepSpeed != nil
        let threshold = moving ? min(2, max(1, error * 0.2)) : min(8, max(2, error * 0.65))
        if stopped || meters < threshold {
            guard dt >= 5, !moving || dt >= 10 else { return nil }
            last = point
            velocity = nil
            return result(0, nil)
        }
        last = point
        return result(filteredDistance(meters, dt: dt, previous: previous, point: point, stepSpeed: stepSpeed), nil)
    }

    // Restrict recovery to active time, even if the last fix predates a pause.
    static func unrecordedStart(segment: Date, lastFix: Date?, end: Date, withSteps: Bool = false) -> Date? {
        let start = max(segment, lastFix ?? segment)
        let duration = end.timeIntervalSince(start)
        let minimum = lastFix == nil ? startSeconds : edgeSeconds
        return (duration > gapSeconds || (withSteps && duration >= minimum)) ? start : nil
    }

    // Prefer a stride measured over a continuous stretch of this run.
    static func stepEstimate(steps: Int, sensorMeters: Double?, stride: Double?,
                             seconds: Double) -> Double? {
        guard seconds >= startSeconds, seconds.isFinite, steps > 0, Double(steps) / seconds <= 4.5 else { return nil }
        guard let meters = stride.map({ $0 * Double(steps) }) ?? sensorMeters,
              meters.isFinite, (0.25...2.5).contains(meters / Double(steps)),
              meters / seconds <= 8 else { return nil }
        return meters
    }
}

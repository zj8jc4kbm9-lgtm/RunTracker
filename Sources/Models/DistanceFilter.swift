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
    private var candidate: RoutePoint?
    private var last: RoutePoint?
    private var lastSeen: Date?
    private var velocity: Double?
    private var variance = 1.0

    static func usable(_ point: RoutePoint) -> Bool {
        CLLocationCoordinate2DIsValid(point.coordinate) &&
            (0...maxAccuracy).contains(point.horizontalAccuracy)
    }

    private func separation(_ a: RoutePoint, _ b: RoutePoint) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    // Scalar Kalman update on speed. Never move the coordinates towards a
    // previous heading, which would cut across bends in the recorded path.
    private mutating func filteredDistance(_ meters: Double, dt: Double, point: RoutePoint) -> Double {
        guard let speed = point.speed, let error = point.speedAccuracy,
              error <= 1.5, speed <= 9, dt <= 6 else {
            velocity = nil
            return meters
        }
        let prediction = velocity ?? speed
        let prior = variance + 0.8 * dt
        let gain = prior / (prior + max(0.04, error * error))
        let estimate = prediction + gain * (speed - prediction)
        variance = (1 - gain) * prior
        velocity = estimate
        guard speed >= 0.6, abs(prediction - speed) < 1.8 else { return meters }
        let noise = max(0, (point.horizontalAccuracy - 4) / 9)
        let weight = min(0.9, noise) / max(1, error * 2)
        return meters + weight * (estimate * dt - meters)
    }

    mutating func accept(_ point: RoutePoint, since start: Date, elapsed: Double,
                         now: Date, resuming: Bool) -> RoutePoint? {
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
        let stopped = (point.speed ?? 10) < 0.45 && (point.speedAccuracy ?? 10) <= 1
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
        let moving = (point.speed ?? 0) >= 0.6 && (point.speedAccuracy ?? 10) <= 1
        let threshold = moving ? min(2, max(1, error * 0.2)) : min(8, max(2, error * 0.65))
        if stopped || meters < threshold {
            guard dt >= 5, !moving || dt >= 10 else { return nil }
            last = point
            velocity = nil
            return result(0, nil)
        }
        last = point
        return result(filteredDistance(meters, dt: dt, point: point), nil)
    }

    // Restrict recovery to active time, even if the last fix predates a pause.
    static func unrecordedStart(segment: Date, lastFix: Date?, end: Date) -> Date? {
        let start = max(segment, lastFix ?? segment)
        return end.timeIntervalSince(start) > gapSeconds ? start : nil
    }

    // Prefer a stride measured over a continuous stretch of this run.
    static func stepEstimate(steps: Int, sensorMeters: Double?, stride: Double?,
                             seconds: Double) -> Double? {
        guard seconds > gapSeconds, steps > 0, Double(steps) / seconds <= 4.5 else { return nil }
        guard let meters = stride.map({ $0 * Double(steps) }) ?? sensorMeters,
              meters.isFinite, (0.25...2.5).contains(meters / Double(steps)),
              meters / seconds <= 8 else { return nil }
        return meters
    }
}

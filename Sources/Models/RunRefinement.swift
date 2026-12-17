import Foundation
import CoreLocation

// Revisit only near-straight moving stretches with enough context on both
// sides of a fix. Keep GPS coordinates and the original segment boundaries.
enum RunRefinement {
    struct Result: Sendable {
        let points: [RoutePoint]
        let adjustment: Double
    }

    static func refine(_ points: [RoutePoint]) -> Result {
        var output = points
        var adjustment = 0.0
        var start = 0
        while start + 4 < points.count {
            var end = start
            while end + 1 < points.count, end - start < 12 {
                let p = points[end + 1]
                let dt = p.timestamp.timeIntervalSince(points[end].timestamp)
                guard p.source == nil, dt > 0, dt <= 3,
                      (p.distanceFromPreviousMeters ?? 0) > 0 else { break }
                end += 1
                if p.timestamp.timeIntervalSince(points[start].timestamp) >= 8 { break }
            }
            guard end - start >= 4 else {
                start = end + 1
                continue
            }
            if let scale = correction(points[start...end]) {
                for index in (start + 1)...end {
                    let before = points[index].distanceFromPreviousMeters ?? 0
                    output[index].distanceFromPreviousMeters = before * scale
                    adjustment += before * (scale - 1)
                }
                start = end
            } else {
                start += 1
            }
        }
        // An isolated lateral spike may survive the live filter even with
        // good reported accuracy. Require a straight approach and exit.
        var index = 2
        while index + 2 < output.count {
            if let corrected = isolatedSpike(output, at: index) {
                let old = (output[index].distanceFromPreviousMeters ?? 0)
                    + (output[index + 1].distanceFromPreviousMeters ?? 0)
                output[index].distanceFromPreviousMeters = corrected.first
                output[index + 1].distanceFromPreviousMeters = corrected.second
                adjustment += corrected.first + corrected.second - old
                index += 3
            } else {
                index += 1
            }
        }
        return Result(points: output, adjustment: adjustment)
    }

    private static func isolatedSpike(_ points: [RoutePoint], at i: Int) -> (first: Double, second: Double)? {
        let a = points[i - 1], p = points[i], b = points[i + 1]
        guard let left = a.speed, let mid = p.speed, let right = b.speed,
              let d1 = p.distanceFromPreviousMeters, let d2 = b.distanceFromPreviousMeters else { return nil }
        let first = (left + mid) * 0.5 * p.timestamp.timeIntervalSince(a.timestamp)
        let second = (mid + right) * 0.5 * b.timestamp.timeIntervalSince(p.timestamp)
        let predicted = first + second
        guard d1 > first * 1.3, d2 > second * 1.3, d1 + d2 - predicted >= 3 else { return nil }
        for j in (i - 2)...(i + 2) {
            let fix = points[j]
            guard fix.source == nil, (0...6).contains(fix.horizontalAccuracy),
                  (0...0.5).contains(fix.speedAccuracy ?? 10), let speed = fix.speed,
                  (1...6.5).contains(speed), abs(speed - mid) <= 0.6 else { return nil }
            if j > i - 2 {
                guard (0.5...2).contains(fix.timestamp.timeIntervalSince(points[j - 1].timestamp)),
                      (fix.distanceFromPreviousMeters ?? 0) > 0 else { return nil }
            }
        }
        let east = 111320 * cos(a.latitude * .pi / 180)
        let x = (b.longitude - a.longitude) * east, y = (b.latitude - a.latitude) * 111132
        let span = hypot(x, y)
        guard span > 3, abs(span - predicted) <= 0.12 * predicted else { return nil }
        func project(_ fix: RoutePoint) -> (along: Double, side: Double) {
            let dx = (fix.longitude - a.longitude) * east
            let dy = (fix.latitude - a.latitude) * 111132
            return ((dx * x + dy * y) / span, abs(dx * y - dy * x) / span)
        }
        let entry = project(points[i - 2]), exit = project(points[i + 2]), peak = project(p)
        guard entry.along < -0.5, exit.along > span + 0.5,
              entry.side < 1, exit.side < 1, peak.side >= 3,
              abs(peak.along - first) <= 1.5 else { return nil }
        return (first, second)
    }

    private static func correction(_ section: ArraySlice<RoutePoint>) -> Double? {
        guard let a = section.first, let b = section.last,
              a.horizontalAccuracy <= 15, b.horizontalAccuracy <= 15 else { return nil }
        let north = 111_132.0
        let east = 111_320 * cos(a.latitude * .pi / 180)
        let x = (b.longitude - a.longitude) * east, y = (b.latitude - a.latitude) * north
        let span = hypot(x, y)
        guard span > 9, span < 100 else { return nil }
        var along = 0.0, path = 0.0, integrated = 0.0
        var timeWithSpeed = 0.0, drift = 0.0
        var previous = a
        var directionChanges = 0, lastSide = 0.0, lastMovement = 0.0
        var meanAccuracy = 0.0, maxOffset = 0.0
        for p in section.dropFirst() {
            let dx = (p.longitude - a.longitude) * east
            let dy = (p.latitude - a.latitude) * north
            let projection = (dx * x + dy * y) / span
            let side = (dy * x - dx * y) / span
            // Reject hairpins, corners and broad curves, even under weak GPS.
            guard projection >= along - 1, abs(side) < min(5, span * 0.19) else { return nil }
            maxOffset = max(maxOffset, abs(side))
            let movement = side - lastSide
            if abs(movement) > 0.8 {
                if movement * lastMovement < 0 { directionChanges += 1 }
                lastMovement = movement
            }
            lastSide = side
            along = projection
            meanAccuracy += p.horizontalAccuracy
            path += p.distanceFromPreviousMeters ?? 0
            let dt = p.timestamp.timeIntervalSince(previous.timestamp)
            if let speed = p.speed, let prior = previous.speed,
               (0.6...7).contains(speed), (0.6...7).contains(prior),
               (p.speedAccuracy ?? 10) <= 0.8, (previous.speedAccuracy ?? 10) <= 0.8 {
                integrated += (prior + speed) * 0.5 * dt
                timeWithSpeed += dt
                drift += (p.speedAccuracy ?? 0) * dt
            }
            previous = p
        }
        let seconds = b.timestamp.timeIntervalSince(a.timestamp)
        guard seconds >= 4, path > 0 else { return nil }
        let chord = CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        meanAccuracy /= Double(section.count - 1)
        let target: Double
        if timeWithSpeed >= seconds * 0.95 {
            let speedDistance = integrated * seconds / timeWithSpeed
            guard abs(speedDistance - chord) <= max(1.5, 0.14 * chord) else { return nil }
            if directionChanges >= 3 && meanAccuracy >= 6 {
                // Both the long baseline and measured speed contradict the zigzag.
                target = speedDistance + (chord - speedDistance) * min(0.45, drift / seconds)
            } else if meanAccuracy <= 5 && directionChanges == 0 && maxOffset <= 0.75 &&
                        abs(speedDistance - chord) > 0.03 * chord {
                target = chord
            } else { return nil }
        } else {
            guard directionChanges >= 3, meanAccuracy >= 6, path > chord * 1.08 else { return nil }
            target = chord
        }
        guard abs(target - path) >= 0.02 else { return nil }
        return max(0.88, min(1.06, target / path))
    }
}

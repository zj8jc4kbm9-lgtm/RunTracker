import Foundation
import CoreLocation

// Local results only. Never change recorded distance, time, or route coordinates.
struct RunMemory: Sendable {
    struct Section: Sendable {
        let start: Double
        let end: Double
        let seconds: Double?
        let usual: Double?
        let best: Double?
        let priorCount: Int
        // Change from the preceding section in this run and across paired past efforts.
        let change: Double?
        let usualChange: Double?
        let weakCount: Int
        let recurringWeakGPS: Bool
        var gain: Double? {
            guard let seconds, let usual else { return nil }
            return usual - seconds
        }
    }

    let matches: Int
    let sections: [Section]
    let theoreticalSeconds: Double?

    // Compare the same fraction of each route. Equal-sized sections avoid a tiny
    // last section when the finish is just beyond a multiple of 500 metres.
    static func analyze(_ run: RunRecord, history: [RunRecord]) -> RunMemory? {
        guard run.distanceMeters >= 500, run.distanceMeters <= 200_000 else { return nil }
        let count = max(2, Int((run.distanceMeters / 500).rounded()))
        guard let current = Trace(run, count: count) else { return nil }
        var previous = Array(repeating: [Double](), count: count)
        var changes = Array(repeating: [Double](), count: count)
        var weakSignal = current.weakSignal.map { $0 ? 1 : 0 }
        var matches = 0
        var seen: Set<UUID> = [run.id]
        for other in history where other.startedAt < run.startedAt &&
            abs(other.distanceMeters - run.distanceMeters) <= 0.06 * run.distanceMeters {
            if Task.isCancelled { return nil }
            guard seen.insert(other.id).inserted, let first = other.points.first, let last = other.points.last,
                  current.start.distance(from: CLLocation(latitude: first.latitude, longitude: first.longitude)) <= 20,
                  current.finish.distance(from: CLLocation(latitude: last.latitude, longitude: last.longitude)) <= 20,
                  let trace = Trace(other, count: count), current.matches(trace) else { continue }
            matches += 1
            for i in 0..<count {
                if trace.weakSignal[i] { weakSignal[i] += 1 }
                if let time = trace.times[i] {
                    previous[i].append(time)
                    if i > 0, let before = trace.times[i - 1] {
                        changes[i].append(before - time)
                    }
                }
            }
        }
        guard matches > 0 else { return nil }
        let length = current.length / Double(count)
        var sections = [Section]()
        for i in 0..<count {
            let n = previous[i].count
            let usual = Self.median(previous[i])
            let best = [previous[i].min(), current.times[i]].compactMap { $0 }.min()
            var change: Double?
            if i > 0, let before = current.times[i - 1], let now = current.times[i] {
                change = before - now
            }
            sections.append(Section(start: Double(i) * length, end: Double(i + 1) * length,
                                    seconds: current.times[i], usual: usual, best: best, priorCount: n,
                                    change: change, usualChange: changes[i].count >= 3 ? Self.median(changes[i]) : nil,
                                    weakCount: weakSignal[i], recurringWeakGPS: matches >= 2 && weakSignal[i] >= 2 &&
                                        weakSignal[i] * 2 >= matches + 1))
        }
        // Never extrapolate a missing section or call this a personal record.
        let eligible = sections.allSatisfy { $0.seconds != nil && $0.priorCount > 0 } &&
            !current.hasBreak
        let theoretical = eligible ? sections.compactMap(\.best).reduce(0, +) : nil
        return RunMemory(matches: matches, sections: sections, theoreticalSeconds: theoretical)
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    private struct Trace {
        let start: CLLocation
        let finish: CLLocation
        let length: Double
        let times: [Double?]
        let weakSignal: [Bool]
        let hasBreak: Bool
        let samples: [CLLocation?]

        init?(_ run: RunRecord, count: Int) {
            guard run.duration > 0, run.points.count >= 12, let first = run.points.first,
                  let last = run.points.last, let startTime = first.elapsedSeconds,
                  let endTime = last.elapsedSeconds, endTime > startTime else { return nil }
            start = CLLocation(latitude: first.latitude, longitude: first.longitude)
            finish = CLLocation(latitude: last.latitude, longitude: last.longitude)
            guard first.horizontalAccuracy <= 25, last.horizontalAccuracy <= 25 else { return nil }
            var lengths = [Double]()
            lengths.reserveCapacity(run.points.count - 1)
            var total = 0.0
            var measured = (first.distanceFromPreviousMeters ?? 0) + (run.trailingGapMeters ?? 0)
            var interrupted = first.source != nil || run.trailingGapMeters != nil
            for (a, b) in zip(run.points, run.points.dropFirst()) {
                if lengths.count % 512 == 0 && Task.isCancelled { return nil }
                guard let recorded = b.distanceFromPreviousMeters, recorded >= 0 else { return nil }
                measured += recorded
                var distance = recorded
                if b.source != nil {
                    interrupted = true
                    // A chord across a missing fix is only an alignment hint. The
                    // affected section is excluded and no position is sampled there.
                    if distance == 0 {
                        distance = CLLocation(latitude: a.latitude, longitude: a.longitude)
                            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
                    }
                }
                total += distance
                lengths.append(distance)
            }
            guard abs(measured - run.distanceMeters) < 1, total >= 450,
                  abs(total - run.distanceMeters) <= 0.07 * run.distanceMeters else { return nil }
            length = total
            hasBreak = interrupted
            let width = total / Double(count)
            let stride = width / 10
            var positions = [CLLocation?]()
            var seconds = Array(repeating: 0.0, count: count)
            var invalid = Array(repeating: false, count: count)
            var poor = invalid
            if first.source != nil { invalid[0] = true; poor[0] = first.source != .resume }
            if run.trailingGapMeters != nil { invalid[count - 1] = true; poor[count - 1] = true }
            var cursor = 0.0
            for i in lengths.indices {
                if i % 512 == 0 && Task.isCancelled { return nil }
                let a = run.points[i], b = run.points[i + 1]
                guard let t0 = a.elapsedSeconds, let t1 = b.elapsedSeconds, t1 >= t0 else { return nil }
                let span = lengths[i], end = cursor + span
                let dt = t1 - t0
                let signal = b.source != .resume && (b.source != nil || span > 80 ||
                    a.horizontalAccuracy > 25 || b.horizontalAccuracy > 25)
                let bad = b.source != nil || signal || span > 12 * dt
                let lower = min(count - 1, Int(cursor / width))
                let upper = min(count - 1, max(lower, Int(ceil(end / width)) - 1))
                for j in lower...upper {
                    let overlap = min(end, Double(j + 1) * width) - max(cursor, Double(j) * width)
                    if span > 0 && overlap < 0.00001 { continue }
                    if bad { invalid[j] = true }
                    if signal { poor[j] = true }
                    seconds[j] += span > 0 ? dt * overlap / span : dt
                }
                while positions.count < count * 10 && span > 0 {
                    let target = (Double(positions.count) + 0.5) * stride
                    if target > end { break }
                    if bad { positions.append(nil); continue }
                    let p = RouteGeometry.interpolate(a.coordinate, b.coordinate, fraction: (target - cursor) / span)
                    positions.append(CLLocation(latitude: p.latitude, longitude: p.longitude))
                }
                cursor = end
            }
            guard positions.count == count * 10 else { return nil }
            samples = positions
            weakSignal = poor
            // Include time before the first and after the last fix. Do not lose
            // stationary seconds at the edges when computing the best combination.
            seconds[0] += startTime
            seconds[count - 1] += run.duration - endTime
            times = seconds.indices.map { invalid[$0] || seconds[$0] <= 0 ? nil : seconds[$0] }
        }

        func matches(_ other: Trace) -> Bool {
            guard abs(other.length - length) <= min(45, length * 0.025) else { return false }
            var sum = 0.0
            var valid = 0
            for (a, b) in zip(samples, other.samples) {
                guard let a, let b else { continue }
                let d = a.distance(from: b)
                guard d <= 35 else { return false }
                sum += d
                valid += 1
            }
            return valid * 10 >= samples.count * 8 && sum <= Double(valid) * 12
        }
    }
}

extension RunRecord {
    // Preserve original kilometre numbers. A pause or zero-length missing fix on
    // a boundary contaminates the following split, never every subsequent split.
    var measuredSplits: [RunSplit] {
        let splits = kilometerSplits
        guard !splits.isEmpty else { return [] }
        var excluded = Set<Int>()
        var distance = 0.0
        var previousTime = 0.0
        var previousPoor = false
        for p in points {
            guard let meters = p.distanceFromPreviousMeters, let time = p.elapsedSeconds else { return [] }
            let end = distance + meters
            if p.source != nil || meters > 80 || previousPoor || p.horizontalAccuracy > 25 || meters > 12 * (time - previousTime) {
                let first = Int(distance / 1000) + 1
                let last = max(first, Int(ceil(end / 1000)))
                excluded.formUnion(first...last)
            }
            distance = end
            previousTime = time
            previousPoor = p.horizontalAccuracy > 25
        }
        guard abs(distance + (trailingGapMeters ?? 0) - distanceMeters) < 1 else { return [] }
        return splits.filter { !excluded.contains($0.kilometer) && $0.seconds > 0 &&
            Double($0.kilometer) * 1000 <= distance + 0.00001 }
    }
}

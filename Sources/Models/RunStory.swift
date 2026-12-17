import Foundation
import CoreLocation

struct RunStory: Sendable {
    struct Moment: Sendable {
        let meters: Double
        let text: String
    }
    var moments: [Moment] = []
    var record: String?
    var repeats = 0
    var paceGain: Int?
    var gps = 0.0
    var steps = 0.0
    var straight = 0.0
    var gaps = 0
    var hasBreak = false
    var complete = false

    init(run: RunRecord, history: [RunRecord]) {
        if let tail = run.trailingGapMeters {
            steps = tail
            if tail == 0 { gaps += 1 }
            hasBreak = true
        }
        for point in run.points {
            let meters = point.distanceFromPreviousMeters ?? 0
            if point.source != nil { hasBreak = true }
            switch point.source {
            case .steps: steps += meters
            case .straight: straight += meters
            case .missing: gaps += 1
            case .resume: break
            case nil: gps += meters
            }
        }
        complete = run.points.count > 1 && abs(gps + steps + straight - run.distanceMeters) < 1
        guard complete, !hasBreak, run.duration > 0 else { return }
        let splits = run.kilometerSplits
        if splits.count >= 2, splits.allSatisfy({ $0.seconds > 0 }),
           let best = splits.min(by: { $0.seconds < $1.seconds }) {
            let seconds = Int(best.seconds.rounded())
            moments.append(Moment(meters: Double(best.kilometer) * 1000,
                                  text: String(format: "Быстрейший км · №%d за %d:%02d",
                                               best.kilometer, seconds / 60, seconds % 60)))
            if let first = splits.first, let last = splits.last,
               first.seconds - last.seconds >= 5, best.kilometer != last.kilometer {
                moments.append(Moment(meters: Double(last.kilometer) * 1000,
                                      text: "Последний полный км быстрее первого на \(Int((first.seconds - last.seconds).rounded())) с"))
            }
        }
        // A first effort earns a medal. A record requires a previous measured effort.
        if let threshold = RunAward.distances.last(where: { RunAward.threshold($0) <= gps }) {
            let target = RunAward.threshold(threshold)
            if let current = run.fastestTime(forDistanceMeters: target) {
                var best = Double.infinity
                for other in history where other.startedAt < run.startedAt && other.id != run.id &&
                    other.distanceMeters >= target {
                    if Task.isCancelled { return }
                    if let seconds = other.fastestTime(forDistanceMeters: target) {
                        best = min(best, seconds)
                        if best <= current { break }
                    }
                }
                if best.isFinite, best - current >= 1 {
                    record = "Рекорд на дистанции " + RunAward.title(threshold) + " · −\(Int((best - current).rounded())) с"
                }
            }
        }
        guard let pace = run.averagePaceSecondsPerKilometer, let path = Self.signature(run) else { return }
        var previous: RunRecord?
        for other in history where other.id != run.id && other.startedAt < run.startedAt &&
            other.duration > 0 && abs(other.distanceMeters - run.distanceMeters) <= run.distanceMeters * 0.03 {
            if Task.isCancelled { return }
            guard let candidate = Self.signature(other) else { continue }
            let errors = zip(path, candidate).map { $0.0.distance(from: $0.1) }
            guard errors.allSatisfy({ $0 <= 65 }), errors.reduce(0, +) / Double(errors.count) <= 25 else { continue }
            repeats += 1
            if previous == nil || other.startedAt > (previous?.startedAt ?? .distantPast) { previous = other }
        }
        if let prior = previous?.averagePaceSecondsPerKilometer {
            paceGain = Int((prior - pace).rounded())
        }
    }

    var comparison: String? {
        guard let gain = paceGain else { return nil }
        let change = gain == 0 ? "темп прежний" : "на \(abs(gain)) с/км " + (gain > 0 ? "быстрее" : "медленнее")
        return "Похожий маршрут · забег №\(repeats + 1)\n\(change) по сравнению с прошлым разом"
    }

    // Sample by travelled distance, independent of running speed and GPS frequency.
    private static func signature(_ run: RunRecord) -> [CLLocation]? {
        guard run.distanceMeters >= 500, run.trailingGapMeters == nil, run.points.count >= 12,
              let start = run.points.first, run.points.allSatisfy({ $0.source == nil }) else { return nil }
        let count = min(256, max(24, Int(run.distanceMeters / 50)))
        var result = [CLLocation(latitude: start.latitude, longitude: start.longitude)]
        var total = 0.0
        for (a, b) in zip(run.points, run.points.dropFirst()) {
            let length = b.distanceFromPreviousMeters ?? 0
            guard length <= 80 else { return nil }
            while length > 0 && result.count <= count {
                let target = Double(result.count) * run.distanceMeters / Double(count)
                if target > total + length + 0.001 { break }
                let point = RouteGeometry.interpolate(a.coordinate, b.coordinate, fraction: (target - total) / length)
                result.append(CLLocation(latitude: point.latitude, longitude: point.longitude))
            }
            total += length
        }
        return result.count == count + 1 && abs(total - run.distanceMeters) < 1 ? result : nil
    }
}

enum RunAward {
    static let distances = [1000, 5000, 10000, 21098, 42195]
    static func title(_ meters: Int) -> String {
        switch meters {
        case 21098: return "Полумарафон"
        case 42195: return "Марафон"
        default: return "\(meters / 1000) км"
        }
    }
    static func threshold(_ meters: Int) -> Double { meters == 21098 ? 21097.5 : Double(meters) }
    static func first(_ meters: Int, in runs: [RunRecord]) -> RunRecord? {
        let threshold = Self.threshold(meters)
        return runs.filter { $0.distanceMeters >= threshold && $0.duration > 0 }
            .min { $0.startedAt < $1.startedAt }
    }
}

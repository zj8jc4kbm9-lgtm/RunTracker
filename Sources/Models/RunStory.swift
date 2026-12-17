import Foundation
import CoreLocation

struct RunStory: Sendable {
    struct Moment: Sendable {
        let meters: Double
        let text: String
    }
    var moments: [Moment] = []
    var record: String?
    var previousBest: Double?
    var routeGain: Int?
    var paceRange: ClosedRange<Int>?
    var splitCount = 0
    var recoveredPercent: Int? {
        let total = gps + steps + straight
        guard complete, total > 0 else { return nil }
        return Int(((steps + straight) / total * 100).rounded())
    }
    var gpsTitle: String {
        if gaps > 0 { return "GPS · пропуски без оценки: \(gaps)" }
        guard let percent = recoveredPercent else { return "GPS · недостаточно данных" }
        if steps + straight > 0 {
            return percent == 0 ? "GPS · восстановлено менее 1%" : "GPS · восстановлено ≈ \(percent)%"
        }
        if poorSignal { return "GPS · есть неточные участки" }
        return hasBreak ? "GPS · запись с паузами" : "GPS · без пропусков"
    }
    var repeats = 0
    var paceGain: Int?
    var gps = 0.0
    var steps = 0.0
    var straight = 0.0
    var gaps = 0
    var hasBreak = false
    var poorSignal = false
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
            if point.horizontalAccuracy > 25 || meters > 80 { poorSignal = true }
            switch point.source {
            case .steps: steps += meters
            case .straight: straight += meters
            case .missing: gaps += 1
            case .resume: break
            case nil: gps += meters
            }
        }
        complete = run.points.count > 1 && abs(gps + steps + straight - run.distanceMeters) < 1
        guard complete, run.duration > 0 else { return }
        let splits = run.measuredSplits
        if splits.count >= 2, splits.allSatisfy({ $0.seconds > 0 }),
           let best = splits.min(by: { $0.seconds < $1.seconds }) {
            splitCount = splits.count
            let seconds = Int(best.seconds.rounded())
            let slowest = splits.map(\.seconds).max() ?? best.seconds
            paceRange = seconds...Int(slowest.rounded())
            moments.append(Moment(meters: Double(best.kilometer) * 1000,
                                  text: String(format: "Быстрейший км · №%d за %d:%02d",
                                               best.kilometer, seconds / 60, seconds % 60)))
            if !hasBreak, !poorSignal, let first = splits.first, let last = splits.last,
               first.seconds - last.seconds >= 5, best.kilometer != last.kilometer {
                moments.append(Moment(meters: Double(last.kilometer) * 1000,
                                      text: "Последний полный км быстрее первого на \(Int((first.seconds - last.seconds).rounded())) с"))
            }
        }
        guard !hasBreak, !poorSignal else { return }
        // Records require a previous measured effort.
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
            guard let candidate = Self.signature(other, sampleCount: path.count - 1) else { continue }
            let errors = zip(path, candidate).map { $0.0.distance(from: $0.1) }
            guard errors.allSatisfy({ $0 <= 65 }), errors.reduce(0, +) / Double(errors.count) <= 25 else { continue }
            repeats += 1
            // A close shape is enough for comparison. Records require matching endpoints
            // and length to avoid rewarding a shorter finish or a parallel street.
            if abs(other.distanceMeters - run.distanceMeters) <= min(25, run.distanceMeters * 0.01),
               (errors.first ?? .infinity) <= 15, (errors.last ?? .infinity) <= 15,
               errors.allSatisfy({ $0 <= 35 }), errors.reduce(0, +) <= Double(errors.count) * 12 {
                previousBest = min(previousBest ?? .infinity, other.duration)
            }
            if previous == nil || other.startedAt > (previous?.startedAt ?? .distantPast) { previous = other }
        }
        if let previousBest, previousBest - run.duration >= 1 {
            routeGain = Int((previousBest - run.duration).rounded())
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
    private static func signature(_ run: RunRecord, sampleCount: Int? = nil) -> [CLLocation]? {
        guard run.distanceMeters >= 500, run.trailingGapMeters == nil, run.points.count >= 12,
              let start = run.points.first, run.points.allSatisfy({ $0.source == nil && $0.horizontalAccuracy <= 25 }) else { return nil }
        let count = sampleCount ?? min(256, max(24, Int(run.distanceMeters / 50)))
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


// Local aggregates only. Never serialize RunRecord into a model request.
struct RunAnalysis {
    let meters: Double
    let seconds: Double
    let continuous: Bool
    let splits: [Double]
    var pace: Double? { meters >= 100 && seconds > 0 ? seconds * 1000 / meters : nil }

    init(_ run: RunRecord) {
        meters = run.distanceMeters
        seconds = run.duration
        continuous = run.hasPlaybackData && run.trailingGapMeters == nil &&
            run.points.allSatisfy { $0.source == nil && $0.horizontalAccuracy <= 25 && ($0.distanceFromPreviousMeters ?? .infinity) <= 80 } &&
            abs(run.points.reduce(0.0) { $0 + ($1.distanceFromPreviousMeters ?? 0) } - run.distanceMeters) < 1
        splits = run.measuredSplits.map(\.seconds)
    }

    var observation: String {
        guard continuous else {
            if splits.isEmpty { return "Для сравнения нет полных километров без пауз или разрывов GPS." }
            return "Для анализа использованы только полные километры без разрывов: \(splits.count)."
        }
        guard splits.count >= 2, let first = splits.first, let last = splits.last else {
            return "Для сравнения начала и финиша нужны два полных километра."
        }
        let delta = Int((last - first).rounded())
        if delta == 0 { return "Первый и последний полные километры заняли одинаковое время с точностью до секунды." }
        return "Последний полный километр на \(abs(delta)) с " + (delta < 0 ? "быстрее" : "медленнее") + " первого."
    }

    var facts: String {
        var fields = ["Дистанция \(Int(meters.rounded())) м", "время \(Int(seconds.rounded())) с"]
        if let pace { fields.append("средний темп \(Int(pace.rounded())) с/км") }
        fields.append(observation)
        if let best = splits.min(), let slow = splits.max(), splits.count >= 2 {
            fields.append("Полных км: \(splits.count), лучший \(Int(best.rounded())) с, самый медленный \(Int(slow.rounded())) с")
        }
        return fields.joined(separator: ". ")
    }
}

struct ProgressPeriod {
    var count = 0
    var meters = 0.0
    var seconds = 0.0
    var days = Set<Date>()

    static func periods(_ runs: [RunRecord], now: Date, calendar: Calendar = .current) -> [Self] {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -29, to: today),
              let prior = calendar.date(byAdding: .day, value: -30, to: start) else { return [Self(), Self()] }
        var values = [Self(), Self()]
        for run in runs where run.startedAt >= prior && run.startedAt <= now {
            let i = run.startedAt >= start ? 0 : 1
            values[i].count += 1
            values[i].meters += run.distanceMeters
            values[i].seconds += run.duration
            values[i].days.insert(calendar.startOfDay(for: run.startedAt))
        }
        return values
    }

    var facts: String {
        "\(count) тренировок, \(days.count) активных дней, \(Int(meters.rounded())) м, \(Int(seconds.rounded())) с"
    }
}

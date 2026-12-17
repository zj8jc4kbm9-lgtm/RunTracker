import Foundation

struct IntervalPlan: Codable, Equatable {
    var enabled = false
    var warmup = 300
    var effort = 120
    var recovery = 60
    var repetitions = 6
    var cooldown = 300
    // nil retains the time-based behaviour of existing plans and checkpoints.
    var warmupMeters: Int? = nil
    var cooldownMeters: Int? = nil

    struct Stage: Equatable {
        let index: Int
        let title: String
        let remaining: Int
        let target: Int
        var byDistance = false

        var remainingText: String {
            if target == 0 { return "" }
            if byDistance { return IntervalPlan.distanceLabel(remaining) }
            return String(format: "%02d:%02d", remaining / 60, remaining % 60)
        }
    }

    static func distanceLabel(_ meters: Int) -> String {
        if meters < 1000 { return "\(meters) м" }
        return (Double(meters) / 1000).formatted(.number.locale(Locale(identifier: "ru_RU"))
            .precision(.fractionLength(0...3))) + " км"
    }

    static func parseKilometers(_ value: String) -> Int? {
        let number = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard number.range(of: #"^[0-9]{1,3}(\.[0-9]{1,3})?$"#, options: .regularExpression) != nil,
              let km = Double(number), (0...100).contains(km) else { return nil }
        return Int((km * 1000).rounded())
    }

    var isValid: Bool {
        (0...3600).contains(warmup) && (0...3600).contains(cooldown) &&
        (1...3600).contains(effort) && (0...3600).contains(recovery) &&
        (1...100).contains(repetitions) &&
        (0...100_000).contains(warmupMeters ?? 0) && (0...100_000).contains(cooldownMeters ?? 0)
    }
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "intervalPlan"),
              let plan = try? JSONDecoder().decode(Self.self, from: data), plan.isValid else { return Self() }
        return plan
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "intervalPlan") }
    }
    var workSeconds: Int { repetitions * (effort + recovery) }

    struct Progress: Codable, Equatable {
        init() {}
        var warmupEnd: Double?
        var completed = false
        // Recompute from the accepted route after a restore or a late step correction.
        private var cooldownOrigin: Double?
        private enum CodingKeys: String, CodingKey { case warmupEnd, completed }

        mutating func invalidateDistance() { cooldownOrigin = nil }

        mutating func update(_ plan: IntervalPlan, elapsed: Double, meters: Double, points: [RoutePoint]) -> Stage {
            if completed { return plan.done }
            if let target = plan.warmupMeters, target > 0, warmupEnd == nil {
                if meters < Double(target) {
                    return Stage(index: 0, title: "Разминка", remaining: Int(ceil(Double(target) - meters)),
                                 target: target, byDistance: true)
                }
                // A GPS batch may span the boundary. Interpolate in active workout
                // time and latch it, so later distance corrections cannot restart warmup.
                var distance = 0.0
                var previous = 0.0
                for point in points {
                    let span = point.distanceFromPreviousMeters ?? 0
                    let time = point.elapsedSeconds ?? elapsed
                    if span > 0 && distance + span >= Double(target) {
                        let fraction = (Double(target) - distance) / span
                        warmupEnd = min(elapsed, previous + fraction * (time - previous))
                        break
                    }
                    previous = time
                    distance += span
                }
                if warmupEnd == nil { warmupEnd = elapsed }
            }
            let start = warmupEnd ?? (plan.warmupMeters == nil ? Double(plan.warmup) : 0)
            let cooldownStart = start + Double(plan.workSeconds)
            if let target = plan.cooldownMeters, target > 0, elapsed >= cooldownStart, cooldownOrigin == nil {
                var before = 0.0
                var previous = 0.0
                for point in points {
                    let span = point.distanceFromPreviousMeters ?? 0
                    let time = point.elapsedSeconds ?? elapsed
                    if time >= cooldownStart {
                        let ratio = time > previous ? (cooldownStart - previous) / (time - previous) : 1
                        cooldownOrigin = before + span * min(1, max(0, ratio))
                        break
                    }
                    before += span
                    previous = time
                }
            }
            let stage = plan.stage(elapsed: elapsed, start: start, distance: max(0, meters - (cooldownOrigin ?? meters)))
            completed = stage.target == 0
            return stage
        }
    }

    private var done: Stage {
        Stage(index: 2 * repetitions + 2, title: "План выполнен", remaining: 0, target: 0)
    }

    private func stage(elapsed: Double, start: Double, distance: Double) -> Stage {
        if elapsed < start {
            return Stage(index: 0, title: "Разминка", remaining: Int(ceil(start - elapsed)), target: warmup)
        }
        let work = max(0, elapsed - start)
        if work < Double(workSeconds) {
            let time = Int(work)
            let cycle = effort + recovery
            let round = time / cycle
            let offset = time % cycle
            let fast = offset < effort
            let name = fast ? "Быстрый отрезок" : "Восстановление"
            return Stage(index: 1 + round * 2 + (fast ? 0 : 1),
                         title: "\(name) \(round + 1)/\(repetitions)",
                         remaining: (fast ? effort : cycle) - offset, target: fast ? effort : recovery)
        }
        let target = cooldownMeters ?? cooldown
        let progress = cooldownMeters == nil ? work - Double(workSeconds) : distance
        if progress >= Double(target) { return done }
        return Stage(index: 2 * repetitions + 1, title: "Заминка",
                     remaining: Int(ceil(Double(target) - progress)), target: target, byDistance: cooldownMeters != nil)
    }
}

import Foundation

struct IntervalPlan: Codable, Equatable {
    var enabled = false
    var warmup = 300
    var effort = 120
    var recovery = 60
    var repetitions = 6
    var cooldown = 300
    struct Stage: Equatable {
        let index: Int
        let title: String
        let remaining: Int
        let duration: Int
    }
    var isValid: Bool {
        (0...3600).contains(warmup) && (0...3600).contains(cooldown) &&
        (1...3600).contains(effort) && (0...3600).contains(recovery) &&
        (1...100).contains(repetitions)
    }
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "intervalPlan"),
              let plan = try? JSONDecoder().decode(Self.self, from: data), plan.isValid else { return Self() }
        return plan
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "intervalPlan") }
    }
    var total: Int { warmup + repetitions * (effort + recovery) + cooldown }
    func stage(at elapsed: Double) -> Stage {
        var t = max(0, Int(elapsed))
        var stages = [("Разминка", warmup)]
        for i in 1...max(1, repetitions) {
            stages.append(("Быстрый отрезок \(i)/\(repetitions)", effort))
            stages.append(("Восстановление \(i)/\(repetitions)", recovery))
        }
        stages.append(("Заминка", cooldown))
        for (i, stage) in stages.enumerated() {
            if t < stage.1 { return Stage(index: i, title: stage.0, remaining: stage.1 - t, duration: stage.1) }
            t -= stage.1
        }
        return Stage(index: stages.count, title: "План выполнен", remaining: 0, duration: 0)
    }
}

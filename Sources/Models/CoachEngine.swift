import Foundation

struct CoachWorkout: Codable, Identifiable {
    var id = UUID()
    let day: Date
    let title: String
    let kilometers: Double
    let explanation: String
    let intervals: IntervalPlan
}
struct CoachSettings: Codable, Equatable {
    var distance = 60.0
    var weeks = 24 // Last duration recommended by the AI; no longer user-selected.
    var raceDate: Date? = nil
    var weekdays = [3, 5, 7]
    var baseline = 0.0
    var tired = false
    var pain = false
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "coachSettings"), let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "coachSettings") } }
}
struct CoachPlanResult {
    let weeks: Int
    let durationRationale: String
    let workouts: [CoachWorkout]
}

struct CoachEngine {
    let settings: CoachSettings
    let runs: [RunRecord]
    var calendar = Calendar.current
    var recentWeekly: Double {
        let start = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: Date())) ?? Date()
        return runs.filter { $0.startedAt >= start }.reduce(0) { $0 + $1.distanceKilometers } / 4
    }
    var longest: Double {
        let start = calendar.date(byAdding: .day, value: -28, to: Date()) ?? Date()
        return runs.filter { $0.startedAt >= start }.map(\.distanceKilometers).max() ?? 0
    }
    var baseline: Double { recentWeekly > 0 ? recentWeekly : settings.baseline }
    var warning: String? {
        if settings.pain { return "При новой или усиливающейся боли тренировки не назначаются. Оцени состояние и при необходимости обратись к врачу." }
        if baseline <= 0 { return "Добавь историю пробежек или укажи привычный недельный километраж." }
        if settings.weekdays.count < 2 { return "Выбери минимум два тренировочных дня." }
        if settings.distance >= 42 && (baseline < 25 || settings.weeks < 20) { return "Текущая база или срок могут быть недостаточны для длинной дистанции. План развивает базу, но не гарантирует готовность к старту." }
        return nil
    }
    func generate(from date: Date = Date()) -> [CoachWorkout] {
        guard !settings.pain, baseline > 0, settings.weekdays.count >= 2 else { return [] }
        let count = settings.weekdays.count
        let first = calendar.startOfDay(for: date)
        var output: [CoachWorkout] = []
        var previousLong = longest > 0 ? longest : baseline * 0.35
        var buildVolume = baseline
        let weeks = max(4, min(52, settings.weeks))
        for week in 0..<weeks {
            let taper = week >= weeks - 2
            let recovery = week % 4 == 3
            if week > 0 && !recovery && !taper && !settings.tired {
                buildVolume = min(buildVolume * 1.05, max(baseline, settings.distance * 1.15))
            }
            let volume = buildVolume * (settings.tired ? 0.75 : 1) * (taper ? (week == weeks - 1 ? 0.55 : 0.75) : (recovery ? 0.75 : 1))
            var dates: [Date] = []
            for offset in 0..<7 {
                if let day = calendar.date(byAdding: .day, value: week * 7 + offset, to: first), settings.weekdays.contains(calendar.component(.weekday, from: day)) { dates.append(day) }
            }
            let long = min(volume * 0.45, previousLong * 1.05, settings.distance >= 42 ? 32 : max(3, settings.distance * 0.9))
            if !recovery && !taper { previousLong = long }
            let easy = max(0, volume - long) / Double(max(1, count - 1))
            for (i, day) in dates.enumerated() {
                let isLong = i == dates.count - 1
                let priorAdjacent = i > 0 && calendar.dateComponents([.day], from: dates[i-1], to: day).day == 1
                let nextAdjacent = i + 1 < dates.count && calendar.dateComponents([.day], from: day, to: dates[i+1]).day == 1
                let quality = i == 0 && count >= 3 && baseline >= 20 && week >= 2 && !settings.tired && !taper && !recovery && !priorAdjacent && !nextAdjacent
                var plan = IntervalPlan()
                if quality { plan.enabled = true; plan.warmup = 600; plan.effort = 60; plan.recovery = 120; plan.repetitions = 4; plan.cooldown = 600 }
                output.append(CoachWorkout(day: day, title: isLong ? "Длительная" : quality ? "Контролируемые интервалы" : "Лёгкий бег", kilometers: ((isLong ? long : easy) * 2).rounded(.down) / 2, explanation: isLong ? "Разговорный темп, без ускорения на финише." : quality ? "Умеренные ускорения, не спринт. Разминка и заминка обязательны." : "Комфортный разговорный темп. При усталости сократи дистанцию.", intervals: plan))
            }
        }
        return output.filter { $0.kilometers >= 1 }
    }
}

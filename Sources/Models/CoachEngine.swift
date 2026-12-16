import Foundation

struct CoachWorkout: Codable, Identifiable {
    var id = UUID()
    var day: Date
    var title: String
    var kilometers: Double
    var explanation: String
    var intervals: IntervalPlan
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
    var referenceDate = Date()
    private var recentRuns: [RunRecord] {
        let start = calendar.date(byAdding: .day, value: -28, to: referenceDate) ?? referenceDate
        return runs.filter {
            $0.startedAt >= start && $0.startedAt <= referenceDate &&
            $0.distanceKilometers.isFinite && $0.distanceKilometers > 0
        }
    }
    var recentWeekly: Double { recentRuns.reduce(0) { $0 + $1.distanceKilometers } / 4 }
    var longest: Double { recentRuns.map(\.distanceKilometers).max() ?? 0 }
    var baseline: Double { recentWeekly > 0 ? recentWeekly : settings.baseline }
    var warning: String? {
        if settings.pain { return "При новой или усиливающейся боли тренировки не назначаются. Оцени состояние и при необходимости обратись к врачу." }
        if baseline <= 0 { return "Добавь историю пробежек или укажи привычный недельный километраж." }
        if settings.weekdays.count < 2 || settings.weekdays.count > 6 { return "Выбери от двух до шести тренировочных дней." }
        if settings.distance >= 42 && baseline < 25 { return "Текущая база может быть недостаточной для длинной дистанции. ИИ должен предложить осторожный базовый план, но это не гарантирует готовность к старту." }
        return nil
    }
}

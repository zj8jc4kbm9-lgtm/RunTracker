import Foundation

/// A provider may suggest a training cycle. Only the device assigns dates and distances.
struct TrainingStrategy: Decodable {
    let weeks: Int
    let rationale: String
    let growthPercent: Double?
    let recoveryEvery: Int?
    let intervals: Bool?

    static func decode(_ text: String, raceWeeks: Int?) -> Self? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let value = try? JSONDecoder().decode(Self.self, from: Data(text[start...end].utf8)),
              raceWeeks.map({ $0 == value.weeks }) ?? (8...52).contains(value.weeks),
              !value.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
}

struct TrainingPlanner {
    let settings: CoachSettings
    let baseline: Double
    let calendar: Calendar
    let start: Date
    let raceWeeks: Int?

    init(settings: CoachSettings, baseline: Double, today: Date, calendar: Calendar = .current) throws {
        guard !settings.pain else { throw CoachAIError.pain }
        guard baseline.isFinite, baseline > 0 else { throw CoachAIError.missingBase }
        let days = Set(settings.weekdays)
        guard (2...6).contains(days.count), days.count == settings.weekdays.count,
              days.allSatisfy({ (1...7).contains($0) }) else { throw CoachAIError.invalidTrainingDays }
        guard let start = calendar.dateInterval(of: .weekOfYear, for: today)?.end else {
            throw CoachAIError.invalidDuration
        }
        self.settings = settings
        self.baseline = baseline
        self.calendar = calendar
        self.start = start
        if let race = settings.raceDate {
            let daysLeft = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: race)).day ?? 0
            guard daysLeft >= 28 else { throw CoachAIError.targetTooSoon }
            guard daysLeft <= 364 else { throw CoachAIError.targetTooFar }
            raceWeeks = (daysLeft + 6) / 7
        } else {
            raceWeeks = nil
        }
    }

    private var defaultWeeks: Int {
        let base = settings.distance <= 10 ? 8 : (settings.distance <= 21.1 ? 12 : 20)
        return baseline < settings.distance ? base + 4 : base
    }

    func makePlan(strategy: TrainingStrategy?, fallbackReason: String = "") throws -> CoachPlanResult {
        let weeks = raceWeeks ?? strategy?.weeks ?? defaultWeeks
        guard (4...52).contains(weeks), settings.distance.isFinite, settings.distance > 0 else {
            throw CoachAIError.invalidDuration
        }
        let frequency = Double(settings.weekdays.count)
        let growth = settings.tired ? 0 : min(5, max(0, strategy?.growthPercent ?? 3)) / 100
        let cycle = strategy?.recoveryEvery == 3 ? 3 : 4
        let base = min(baseline, frequency * 45) * (settings.tired ? 0.75 : 1)
        let ceiling = min(base * 1.5, max(base, settings.distance * 1.5))
        let raceDay = settings.raceDate.map { calendar.startOfDay(for: $0) }
        var previous = baseline
        var buildVolume = base
        var workouts: [CoachWorkout] = []
        let scheduledWeeks = (0..<weeks).map { week in
            (0..<7).compactMap { calendar.date(byAdding: .day, value: week * 7 + $0, to: start) }
                .filter { date in
                    settings.weekdays.contains(calendar.component(.weekday, from: date)) &&
                        (raceDay.map { date < $0 } ?? true)
                }
        }.filter { !$0.isEmpty }
        let usedWeeks = scheduledWeeks.count
        for (week, dates) in scheduledWeeks.enumerated() {
            let count = Double(dates.count)
            let taper = week >= usedWeeks - (usedWeeks >= 12 ? 2 : 1)
            let recovery = (week + 1).isMultiple(of: cycle)
            if week > 0 && !recovery && !taper {
                buildVolume = min(ceiling, buildVolume * (1 + growth))
            }
            let factor: Double = taper ? (week == usedWeeks - 1 ? 0.65 : 0.82) : (recovery ? 0.85 : 1)
            let limit = max(previous * 1.15, previous + 2)
            let target = min(limit, max(0.5 * count, buildVolume * factor * count / frequency))
            guard target >= 0.5 * count else {
                throw CoachAIError.unsafePlan("для текущей базы выбрано слишком много дней")
            }
            let long = dates.count >= 3 && !settings.tired && !taper && !recovery && target / count >= 2
            let share = long ? min(0.40, 1.35 / count) : 1 / count
            let regular = target * (1 - share) / max(1, count - 1)
            var total = 0.0
            for (index, date) in dates.enumerated() {
                let last = index == dates.count - 1
                let distance = min(45, max(0.5, floor((last ? target * share : regular) * 10 + 1e-8) / 10))
                let isLong = long && last && distance <= 0.45 * (total + distance)
                let quality = strategy?.intervals == true && long && index == 0 && week >= 2 &&
                    baseline >= 20 && distance >= 5 && baseline >= settings.distance / 2
                let title = isLong ? "Длительный бег" : (quality ? "Умеренные интервалы" : "Лёгкий бег")
                let note: String
                if isLong { note = "Ровный разговорный темп. Цель — время на ногах без ускорения на финише." }
                else if quality { note = "После разминки — четыре умеренных отрезка по минуте с двумя минутами лёгкого бега. Остаток дистанции беги спокойно." }
                else if taper || recovery || settings.tired { note = "Сниженный объём для восстановления. Держи комфортный темп." }
                else { note = "Беги в темпе, при котором можно говорить полными фразами. При необходимости чередуй бег с шагом." }
                let intervals = quality ? IntervalPlan(enabled: true, warmup: 300, effort: 60, recovery: 120, repetitions: 4, cooldown: 300) : IntervalPlan()
                workouts.append(CoachWorkout(day: date, title: title, kilometers: distance, explanation: note, intervals: intervals))
                total += distance
            }
            guard total <= limit + 0.001 else { throw CoachAIError.unsafePlan("превышен недельный объём") }
            previous = total
        }
        guard !workouts.isEmpty else { throw CoachAIError.incompletePlan }
        let reason = strategy.map { "Стратегия ИИ · " + String($0.rationale.prefix(600)) } ??
            fallbackReason + "Базовый план рассчитан на устройстве по цели, объёму и доступным дням."
        return CoachPlanResult(weeks: usedWeeks, durationRationale: reason, workouts: workouts)
    }
}

import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.firstWeekday = 2
calendar.timeZone = TimeZone(identifier: "America/New_York")!
let today = calendar.date(from: DateComponents(year: 2026, month: 2, day: 18))!
var settings = CoachSettings()
func planner(_ baseline: Double) throws -> TrainingPlanner {
    try TrainingPlanner(settings: settings, baseline: baseline, today: today, calendar: calendar)
}

let response = #"{"weeks":12,"rationale":"Базовый цикл","growthPercent":90,"recoveryEvery":3,"intervals":true}"#
let strategy = TrainingStrategy.decode(response, raceWeeks: nil)!
precondition(TrainingStrategy.decode("нет ответа", raceWeeks: nil) == nil)
precondition(TrainingStrategy.decode(response, raceWeeks: 10) == nil)
precondition(TrainingStrategy.decode(#"{"weeks":900,"rationale":"x"}"#, raceWeeks: nil) == nil)
var checks = 0
for days in 2...6 {
    settings.weekdays = Array([2, 4, 6, 1, 3, 5].prefix(days))
    for base in [5.0, 20, 40, 200] {
        for tired in [true, false] {
            settings.tired = tired
            for advice in [strategy, nil] {
                let plan = try planner(base).makePlan(strategy: advice)
                let rows = plan.workouts
                precondition(rows.count == days * plan.weeks)
                precondition(Set(rows.map(\.day)).count == rows.count)
                precondition(rows.allSatisfy { settings.weekdays.contains(calendar.component(.weekday, from: $0.day)) })
                precondition(rows.allSatisfy { (0.5...45).contains($0.kilometers) && !$0.explanation.isEmpty })
                if tired || advice == nil { precondition(!rows.contains { $0.intervals.enabled }) }
                var previous = base
                for index in stride(from: 0, to: rows.count, by: days) {
                    let week = rows[index..<(index + days)]
                    let km = week.reduce(0.0) { $0 + $1.kilometers }
                    precondition(km <= max(previous * 1.15, previous + 2) + 0.001)
                    precondition(week.filter { $0.intervals.enabled }.count <= 1)
                    for run in week where run.title == "Длительный бег" {
                        precondition(run.kilometers <= km * 0.45 + 0.001)
                    }
                    previous = km
                }
                checks += 1
            }
        }
    }
}
settings = CoachSettings()
settings.pain = true
precondition((try? planner(20)) == nil)
settings.pain = false
precondition((try? planner(0)) == nil)
settings.weekdays = [3, 3]
precondition((try? planner(20)) == nil)
settings.weekdays = [3, 5, 7]
let start = try planner(20).start
for days in [27, 28, 29, 30, 364, 365] {
    settings.raceDate = calendar.date(byAdding: .day, value: days, to: start)
    if days < 28 || days > 364 {
        precondition((try? planner(20)) == nil)
    } else {
        let plan = try planner(20).makePlan(strategy: nil)
        precondition(plan.workouts.allSatisfy { $0.day < settings.raceDate! })
        precondition(plan.workouts.count == days / 7 * 3 + (days == 30 ? 1 : 0))
    }
}
print("PASS: \(checks) plans plus calendar, provider response and input checks")

for input in ["0", "-1", "200,1", "2.75", "7,", "1e2", "NaN", ""] {
    precondition(WeeklyGoal.parse(input) == nil)
}
for input in ["7,5", " 7.5 "] {
    precondition(WeeklyGoal.parse(input) == 7.5)
}
for tenths in 1...2000 {
    let km = Double(tenths) / 10
    precondition(WeeklyGoal.parse(WeeklyGoal.label(km)) == km)
}
precondition(WeeklyGoal.remaining(7.5, total: 7.5) == "Цель выполнена")
precondition(WeeklyGoal.remaining(7.5, total: 7.49) == "Осталось меньше 100 м")
precondition(WeeklyGoal.remaining(7.5, total: 7.3) == "Осталось 0,2 км")
print("PASS: 2000 weekly targets, decimal input, bounds and remaining distance")

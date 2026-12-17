import Foundation

enum WeeklyGoal {
    static let limits = 0.1...200.0

    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard cleaned.range(of: #"^[0-9]{1,3}(\.[0-9])?$"#, options: .regularExpression) != nil,
              let value = Double(cleaned), limits.contains(value) else { return nil }
        return value
    }

    static func label(_ km: Double) -> String {
        km.formatted(.number.locale(Locale(identifier: "ru_RU")).grouping(.never).precision(.fractionLength(0...1)))
    }

    static func remaining(_ goal: Double, total: Double) -> String {
        let left = goal - total
        guard left > 0 else { return "Цель выполнена" }
        if left < 0.1 - 1e-9 { return "Осталось меньше 100 м" }
        return "Осталось \(label((left * 10 - 1e-9).rounded(.up) / 10)) км"
    }
}

struct RunNotice {
    enum Kind: String, CaseIterable {
        case summary, goal, inactivity
        var id: String { "runtracker.notice." + rawValue }
    }
    let kind: Kind
    let date: Date
    let title: String
    let body: String

    static func plan(runs: [RunRecord], now: Date, calendar: Calendar,
                     goalKM: Double, miles: Bool) -> [RunNotice] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return [] }
        var latest: Date?
        var meters = 0.0
        for run in runs where run.startedAt <= now && run.distanceMeters > 0 && run.duration > 0 {
            latest = max(latest ?? run.startedAt, run.startedAt)
            if run.startedAt >= week.start { meters += run.distanceMeters }
        }
        guard let latest else { return [] }
        var notices = [RunNotice]()
        func add(_ kind: Kind, _ base: Date, _ days: Int, _ hour: Int, _ title: String, _ body: String) {
            guard let day = calendar.date(byAdding: .day, value: days, to: base),
                  let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                  date > now else { return }
            notices.append(RunNotice(kind: kind, date: date, title: title, body: body))
        }
        func distance(_ value: Double) -> String {
            let units = value / (miles ? 1609.344 : 1000)
            let label = units < 0.1 ? "меньше 0,1" : WeeklyGoal.label(units)
            return label + (miles ? " ми" : " км")
        }
        if meters > 0 {
            add(.summary, week.end, -1, 20, "Итоги недели", "За эту неделю ты пробежал \(distance(meters)).")
            let left = goalKM * 1000 - meters
            if left > 0 {
                add(.goal, week.end, -3, 17, "Цель на неделю", "До цели осталось \(distance(left)).")
            }
        }
        add(.inactivity, latest, 5, 11, "Как насчёт пробежки?", "Если есть настроение, можно начать с лёгкого бега.")
        return notices
    }
}

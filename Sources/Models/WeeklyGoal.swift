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

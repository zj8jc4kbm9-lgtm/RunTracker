import ActivityKit
import Foundation

struct RunActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distanceMeters: Double
        var elapsedSeconds: Double
        var averagePace: Double?
        var runningSince: Date?
        var currentPace: Double? = nil
        var remainingMeters: Double? = nil
        var miles: Bool? = nil
        var units: RunUnits { RunUnits(miles: miles ?? false) }
    }
    var startedAt: Date
}

struct RunUnits {
    let miles: Bool
    static var current: Self { Self(miles: UserDefaults.standard.bool(forKey: "runMiles")) }
    var meters: Double { miles ? 1609.344 : 1000 }
    var label: String { miles ? "ми" : "км" }
    func distance(_ value: Double) -> String { String(format: "%.2f", value / meters) + " " + label }
    func pace(_ seconds: Double?) -> Double? { seconds.map { $0 * meters / 1000 } }
}

struct WeekSummary: Codable {
    static let kind = "RunWeeklyGoal"
    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.runtracker.app")?
            .appendingPathComponent("week.json")
    }
    let end: Date
    let meters: Double
    let goal: Double
    let count: Int
    let seconds: Double
    let miles: Bool
}

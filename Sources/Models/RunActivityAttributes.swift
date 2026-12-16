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
    }
    var startedAt: Date
}

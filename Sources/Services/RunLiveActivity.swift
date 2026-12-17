import ActivityKit
import Foundation

@MainActor
final class RunLiveActivity {
    private var activity: Activity<RunActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var pending: Task<Void, Never>?

    func update(startedAt: Date, distance: Double, elapsed: Double, running: Bool, currentPace: Double?, targetDistance: Double?, force: Bool = false) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard force || Date().timeIntervalSince(lastUpdate) >= 15 else { return }
        lastUpdate = Date()
        let state = RunActivityAttributes.ContentState(
            distanceMeters: distance, elapsedSeconds: elapsed,
            averagePace: distance >= 50 ? elapsed / (distance / 1000) : nil,
            runningSince: running ? Date().addingTimeInterval(-elapsed) : nil,
            currentPace: currentPace, remainingMeters: targetDistance.map { max(0, $0 - distance) }, miles: RunUnits.current.miles)
        let content = ActivityContent(state: state, staleDate: nil)
        if activity == nil {
            activity = Activity<RunActivityAttributes>.activities.first { $0.attributes.startedAt == startedAt }
        }
        if activity == nil {
            activity = try? Activity.request(attributes: RunActivityAttributes(startedAt: startedAt), content: content, pushType: nil)
        } else if let activity {
            pending?.cancel()
            pending = Task { if !Task.isCancelled { await activity.update(content) } }
        }
    }

    func end(distance: Double, elapsed: Double) {
        pending?.cancel()
        let state = RunActivityAttributes.ContentState(distanceMeters: distance, elapsedSeconds: elapsed, averagePace: distance >= 50 ? elapsed / (distance / 1000) : nil, runningSince: nil, miles: RunUnits.current.miles)
        let activities = Activity<RunActivityAttributes>.activities
        activity = nil
        lastUpdate = .distantPast
        Task {
            for item in activities {
                await item.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            }
        }
    }
}

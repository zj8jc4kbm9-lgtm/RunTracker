import AppIntents

struct ToggleRunPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Пауза или продолжение тренировки"
    static var description = IntentDescription("Приостанавливает или продолжает текущую запись RunTracker.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if RUNTRACKER_APP
        let tracker = LocationTrackingManager.shared
        if tracker.isTracking {
            if tracker.isPaused { tracker.resume() }
            else { tracker.pause() }
        }
        #endif
        return .result()
    }
}

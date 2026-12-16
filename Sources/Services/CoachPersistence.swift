import Foundation

enum CoachPersistence {
    private static let chatKey = "coachChatV1"
    private static let planKey = "coachPlanV1"

    struct SavedPlan: Codable {
        let weeks: Int
        let durationRationale: String
        let workouts: [CoachWorkout]
    }
    static func loadChat() -> [CoachChatMessage] {
        guard let data = UserDefaults.standard.data(forKey: chatKey) else { return [] }
        return (try? JSONDecoder().decode([CoachChatMessage].self, from: data)) ?? []
    }
    static func saveChat(_ messages: [CoachChatMessage]) {
        if let data = try? JSONEncoder().encode(Array(messages.suffix(200))) {
            UserDefaults.standard.set(data, forKey: chatKey)
        }
    }
    static func loadPlan() -> SavedPlan? {
        guard let data = UserDefaults.standard.data(forKey: planKey) else { return nil }
        return try? JSONDecoder().decode(SavedPlan.self, from: data)
    }
    static func savePlan(_ result: CoachPlanResult) {
        let value = SavedPlan(weeks: result.weeks, durationRationale: result.durationRationale, workouts: result.workouts)
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: planKey) }
    }
    static func clearPlan() { UserDefaults.standard.removeObject(forKey: planKey) }
}

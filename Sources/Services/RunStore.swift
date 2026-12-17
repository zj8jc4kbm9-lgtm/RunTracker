import Foundation
import SwiftUI
import WidgetKit

@MainActor
final class RunStore: ObservableObject {
    @Published private(set) var runs: [RunRecord] = []
    @Published var errorMessage: String?
    @Published private(set) var canWrite = false
    private let fileURL: URL

    @Published private(set) var loading = true
    private var lastWrite: Task<Bool, Never>?

    init(fileURL: URL = URL.documentsDirectory.appendingPathComponent("runs.json")) {
        self.fileURL = fileURL
        enqueue(.load)
    }

    func add(_ run: RunRecord) async -> Bool {
        await enqueue(.insert([run])).value
    }

    func assign(_ shoe: RunningShoe?, to id: UUID) {
        guard shoe?.valid != false else { return }
        enqueue(.shoe(id, shoe))
    }

    func delete(at offsets: IndexSet) {
        guard canWrite, offsets.allSatisfy({ runs.indices.contains($0) }) else { return }
        // Capture stable IDs before a pending save changes the visible order.
        enqueue(.remove(Set(offsets.map { runs[$0].id })))
    }

    func mergeBackup(_ imported: [RunRecord]) async -> Bool {
        await enqueue(.insert(imported)).value
    }

    // Serialize the entire read/modify/publish cycle, even across actor suspension.
    @discardableResult
    private func enqueue(_ change: RunDatabase.Change) -> Task<Bool, Never> {
        let previous = lastWrite
        let task = Task { @MainActor in
            _ = await previous?.value
            let snapshot = canWrite ? runs : nil
            let url = fileURL
            defer { loading = false }
            do {
                let updated = try await Task.detached(priority: .userInitiated) {
                    try RunDatabase(legacy: url).apply(change, snapshot: snapshot)
                }.value
                canWrite = true
                errorMessage = nil
                runs = updated
                refreshWidget()
                return true
            } catch {
                if snapshot == nil {
                    errorMessage = "Не удалось открыть историю. Исходные данные сохранены. \(error.localizedDescription)"
                } else {
                    errorMessage = "Изменения не сохранены. \(error.localizedDescription)"
                }
                return false
            }
        }
        lastWrite = task
        return task
    }

    func refreshWidget() {
        let now = Date()
        guard canWrite, let file = WeekSummary.file,
              let week = Calendar.current.dateInterval(of: .weekOfYear, for: now) else { return }
        let items = runs.filter { $0.startedAt >= week.start && $0.startedAt <= now }
        let goal = UserDefaults.standard.object(forKey: "weeklyDistanceGoal") as? Double ?? 40
        let summary = WeekSummary(end: week.end, meters: items.reduce(0) { $0 + $1.distanceMeters },
                                  goal: goal * 1000, count: items.count, seconds: items.reduce(0) { $0 + $1.duration },
                                  miles: RunUnits.current.miles)
        guard let data = try? JSONEncoder().encode(summary), (try? Data(contentsOf: file)) != data else { return }
        do {
            try data.write(to: file, options: .atomic)
            WidgetCenter.shared.reloadTimelines(ofKind: WeekSummary.kind)
        } catch { return }
    }
}

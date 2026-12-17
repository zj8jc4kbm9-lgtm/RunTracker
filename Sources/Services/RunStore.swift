import Foundation
import SwiftUI
import WidgetKit

@MainActor
final class RunStore: ObservableObject {
    @Published private(set) var runs: [RunRecord] = []
    @Published var errorMessage: String?
    @Published private(set) var canWrite = false
    private let fileURL: URL

    init(fileURL: URL = URL.documentsDirectory.appendingPathComponent("runs.json")) {
        self.fileURL = fileURL
        load()
    }

    @discardableResult
    func add(_ run: RunRecord) -> Bool {
        guard canWrite || load() else { return false }
        if runs.contains(where: { $0.id == run.id }) { return true }
        var updated = runs
        updated.insert(run, at: 0)
        return commit(updated)
    }

    func assign(_ shoe: RunningShoe?, to id: UUID) {
        guard let index = runs.firstIndex(where: { $0.id == id }), shoe?.valid != false else { return }
        var updated = runs
        updated[index].shoe = shoe
        _ = commit(updated)
    }

    func delete(at offsets: IndexSet) {
        guard canWrite, offsets.allSatisfy({ runs.indices.contains($0) }) else { return }
        var updated = runs
        updated.remove(atOffsets: offsets)
        _ = commit(updated)
    }

    func mergeBackup(_ imported: [RunRecord]) -> Bool {
        guard canWrite || load() else { return false }
        guard imported.allSatisfy({ $0.isValidForImport }) else {
            errorMessage = "Резервная копия содержит некорректные данные."
            return false
        }
        var ids = Set(runs.map(\.id))
        var updated = runs
        for run in imported where ids.insert(run.id).inserted { updated.append(run) }
        return commit(updated.sorted { $0.startedAt > $1.startedAt })
    }

    @discardableResult
    private func load() -> Bool {
        do {
            let saved = try RunFiles.read([RunRecord].self, from: fileURL) ?? []
            guard saved.allSatisfy({ $0.isValidForImport }) else { throw CocoaError(.fileReadCorruptFile) }
            runs = saved.sorted { $0.startedAt > $1.startedAt }
            canWrite = true
            errorMessage = nil
            refreshWidget()
            return true
        } catch {
            canWrite = false
            errorMessage = "Не удалось прочитать историю. Исходный файл сохранён и защищён от перезаписи."
            return false
        }
    }

    private func commit(_ updated: [RunRecord]) -> Bool {
        guard canWrite else {
            errorMessage = "История недоступна. Сохранение заблокировано для защиты данных."
            return false
        }
        do {
            try RunFiles.write(updated, to: fileURL)
            errorMessage = nil
            runs = updated
            refreshWidget()
            return true
        } catch {
            errorMessage = "Не удалось сохранить тренировку: \(error.localizedDescription)"
            return false
        }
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

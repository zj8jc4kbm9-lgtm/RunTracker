import Foundation
import SwiftUI

@MainActor
final class RunStore: ObservableObject {
    @Published private(set) var runs: [RunRecord] = []
    @Published var errorMessage: String?
    private var canWrite = true

    private var fileURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("runs.json")
    }

    init() {
        load()
    }

    @discardableResult
    func add(_ run: RunRecord) -> Bool {
        if runs.contains(where: { $0.id == run.id }) { return true }
        var updated = runs
        updated.insert(run, at: 0)
        return commit(updated)
    }

    func delete(at offsets: IndexSet) {
        var updated = runs
        updated.remove(atOffsets: offsets)
        _ = commit(updated)
    }

    func mergeBackup(_ imported: [RunRecord]) -> Bool {
        let valid: Bool = imported.allSatisfy { (run: RunRecord) -> Bool in
            guard run.distanceMeters.isFinite, run.distanceMeters >= 0,
                  run.duration.isFinite, run.duration >= 0 else { return false }
            return run.points.allSatisfy { (point: RoutePoint) -> Bool in
                point.latitude.isFinite && point.latitude >= -90.0 && point.latitude <= 90.0 &&
                point.longitude.isFinite && point.longitude >= -180.0 && point.longitude <= 180.0
            }
        }
        guard valid else {
            errorMessage = "Резервная копия содержит некорректные данные."
            return false
        }
        var ids = Set(runs.map(\.id))
        var updated = runs
        for run in imported where ids.insert(run.id).inserted { updated.append(run) }
        return commit(updated.sorted { $0.startedAt > $1.startedAt })
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            runs = try JSONDecoder().decode([RunRecord].self, from: data)
                .sorted { $0.startedAt > $1.startedAt }
        } catch {
            canWrite = false
            errorMessage = "Не удалось прочитать историю. Исходный файл сохранён и защищён от перезаписи."
        }
    }

    private func commit(_ updated: [RunRecord]) -> Bool {
        guard canWrite else {
            errorMessage = "История недоступна. Сохранение заблокировано для защиты данных."
            return false
        }
        do {
            let data = try JSONEncoder().encode(updated)
            try data.write(to: fileURL, options: [.atomic])
            runs = updated
            return true
        } catch {
            errorMessage = "Не удалось сохранить тренировку: \(error.localizedDescription)"
            return false
        }
    }
}

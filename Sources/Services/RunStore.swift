import Foundation
import SwiftUI

@MainActor
final class RunStore: ObservableObject {
    @Published private(set) var runs: [RunRecord] = []

    private var fileURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("runs.json")
    }

    init() {
        load()
    }

    func add(_ run: RunRecord) {
        runs.insert(run, at: 0)
        save()
    }

    func delete(at offsets: IndexSet) {
        runs.remove(atOffsets: offsets)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            runs = []
            return
        }

        do {
            runs = try JSONDecoder().decode([RunRecord].self, from: data)
                .sorted { $0.startedAt > $1.startedAt }
        } catch {
            runs = []
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(runs)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            print("Не удалось сохранить тренировки: \(error)")
        }
    }
}

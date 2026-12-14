import Foundation
import SwiftUI
import CoreLocation

@MainActor
final class PlannedRouteStore: ObservableObject {
    @Published private(set) var routes: [PlannedRoute] = []

    private var fileURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("planned-routes.json")
    }

    init() {
        load()
    }

    func add(name: String, distanceMeters: Double, coordinates: [CLLocationCoordinate2D]) {
        guard coordinates.count >= 2 else { return }

        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let route = PlannedRoute(
            id: UUID(),
            name: cleanedName.isEmpty ? "Маршрут \(routes.count + 1)" : cleanedName,
            createdAt: Date(),
            distanceMeters: distanceMeters,
            coordinates: coordinates.map(PlannedRouteCoordinate.init)
        )
        routes.insert(route, at: 0)
        save()
    }

    func delete(at offsets: IndexSet) {
        routes.remove(atOffsets: offsets)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            routes = []
            return
        }

        do {
            routes = try JSONDecoder().decode([PlannedRoute].self, from: data)
                .sorted { $0.createdAt > $1.createdAt }
        } catch {
            routes = []
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(routes)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            print("Не удалось сохранить маршруты: \(error)")
        }
    }
}

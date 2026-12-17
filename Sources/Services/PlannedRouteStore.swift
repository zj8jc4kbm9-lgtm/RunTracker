import Foundation
import SwiftUI
import CoreLocation

@MainActor
final class PlannedRouteStore: ObservableObject {
    @Published private(set) var routes: [PlannedRoute] = []

    @Published var errorMessage: String?
    private let fileURL: URL
    private var canWrite = false

    init(fileURL: URL = URL.documentsDirectory.appendingPathComponent("planned-routes.json")) {
        self.fileURL = fileURL
        load()
    }

    @discardableResult
    func add(name: String, distanceMeters: Double, coordinates: [CLLocationCoordinate2D]) -> Bool {
        guard coordinates.count >= 2, distanceMeters.isFinite, distanceMeters > 0,
              coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else {
            errorMessage = "Для маршрута нужны разные точки на карте."
            return false
        }
        guard canWrite || load() else { return false }
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let route = PlannedRoute(
            id: UUID(),
            name: cleanedName.isEmpty ? "Маршрут \(routes.count + 1)" : cleanedName,
            createdAt: Date(),
            distanceMeters: distanceMeters,
            coordinates: coordinates.map(PlannedRouteCoordinate.init)
        )
        return commit([route] + routes)
    }

    func delete(at offsets: IndexSet) {
        guard canWrite, offsets.allSatisfy({ routes.indices.contains($0) }) else { return }
        var updated = routes
        updated.remove(atOffsets: offsets)
        _ = commit(updated)
    }

    @discardableResult
    private func load() -> Bool {
        do {
            let saved = try RunFiles.read([PlannedRoute].self, from: fileURL) ?? []
            guard saved.allSatisfy({ route in
                route.distanceMeters >= 0 && route.distanceMeters <= 10_000_000 &&
                route.coordinates.allSatisfy { CLLocationCoordinate2DIsValid($0.coordinate) }
            }) else { throw CocoaError(.fileReadCorruptFile) }
            routes = saved.sorted { $0.createdAt > $1.createdAt }
            canWrite = true
            return true
        } catch {
            errorMessage = "Не удалось открыть маршруты. Файл защищён от перезаписи."
            return false
        }
    }

    private func commit(_ updated: [PlannedRoute]) -> Bool {
        do {
            try RunFiles.write(updated, to: fileURL)
            routes = updated
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Не удалось сохранить маршруты. Изменения не записаны."
            return false
        }
    }
}

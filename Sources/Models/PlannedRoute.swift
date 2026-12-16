import Foundation
import CoreLocation

struct PlannedRouteCoordinate: Codable, Identifiable, Sendable {
    let id: UUID
    let latitude: Double
    let longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        id = UUID()
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct PlannedRoute: Codable, Identifiable {
    let id: UUID
    var name: String
    let createdAt: Date
    let distanceMeters: Double
    let coordinates: [PlannedRouteCoordinate]

    var distanceKilometers: Double {
        distanceMeters / 1_000
    }

    var kilometerMarkers: [KilometerMarker] {
        RouteGeometry.kilometerMarkers(for: coordinates.map(\.coordinate))
    }
}

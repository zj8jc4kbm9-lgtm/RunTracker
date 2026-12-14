import Foundation
import CoreLocation

struct RoutePoint: Codable, Identifiable {
    var id: UUID
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let altitude: Double
    let horizontalAccuracy: Double

    init(location: CLLocation) {
        id = UUID()
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        timestamp = location.timestamp
        altitude = location.altitude
        horizontalAccuracy = location.horizontalAccuracy
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct RunRecord: Codable, Identifiable {
    let id: UUID
    let startedAt: Date
    let duration: TimeInterval
    let distanceMeters: Double
    let points: [RoutePoint]

    var averagePaceSecondsPerKilometer: Double? {
        guard distanceMeters >= 10 else { return nil }
        return duration / (distanceMeters / 1_000)
    }

    var distanceKilometers: Double {
        distanceMeters / 1_000
    }
}

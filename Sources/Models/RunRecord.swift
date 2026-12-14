import Foundation
import CoreLocation

struct RoutePoint: Codable, Identifiable, Sendable {
    var id: UUID
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let altitude: Double
    let horizontalAccuracy: Double
    let elapsedSeconds: TimeInterval?
    let distanceFromPreviousMeters: Double?

    init(
        location: CLLocation,
        elapsedSeconds: TimeInterval? = nil,
        distanceFromPreviousMeters: Double? = nil
    ) {
        id = UUID()
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        timestamp = location.timestamp
        altitude = location.altitude
        horizontalAccuracy = location.horizontalAccuracy
        self.elapsedSeconds = elapsedSeconds
        self.distanceFromPreviousMeters = distanceFromPreviousMeters
    }

    func withTrackingMetrics(elapsedSeconds: TimeInterval, distanceFromPreviousMeters: Double) -> RoutePoint {
        RoutePoint(
            id: id,
            latitude: latitude,
            longitude: longitude,
            timestamp: timestamp,
            altitude: altitude,
            horizontalAccuracy: horizontalAccuracy,
            elapsedSeconds: elapsedSeconds,
            distanceFromPreviousMeters: distanceFromPreviousMeters
        )
    }

    private init(
        id: UUID,
        latitude: Double,
        longitude: Double,
        timestamp: Date,
        altitude: Double,
        horizontalAccuracy: Double,
        elapsedSeconds: TimeInterval?,
        distanceFromPreviousMeters: Double?
    ) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.altitude = altitude
        self.horizontalAccuracy = horizontalAccuracy
        self.elapsedSeconds = elapsedSeconds
        self.distanceFromPreviousMeters = distanceFromPreviousMeters
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct RunSplit: Identifiable {
    let kilometer: Int
    let seconds: TimeInterval
    var id: Int { kilometer }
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

    /// Full kilometre splits, calculated from elapsed workout time so pauses aren't counted.
    var kilometerSplits: [RunSplit] {
        guard points.count > 1,
              points.allSatisfy({ $0.elapsedSeconds != nil }) else { return [] }

        var cumulativeDistance = 0.0
        var nextBoundary = 1_000.0
        var previousBoundaryTime = 0.0
        var splits: [RunSplit] = []

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let segmentDistance = current.distanceFromPreviousMeters ?? 0
            guard segmentDistance > 0,
                  let previousTime = previous.elapsedSeconds,
                  let currentTime = current.elapsedSeconds,
                  currentTime >= previousTime else { continue }

            let segmentStartDistance = cumulativeDistance
            let segmentEndDistance = cumulativeDistance + segmentDistance

            while nextBoundary <= segmentEndDistance {
                let fraction = (nextBoundary - segmentStartDistance) / segmentDistance
                let boundaryTime = previousTime + fraction * (currentTime - previousTime)
                splits.append(RunSplit(
                    kilometer: splits.count + 1,
                    seconds: max(0, boundaryTime - previousBoundaryTime)
                ))
                previousBoundaryTime = boundaryTime
                nextBoundary += 1_000
            }

            cumulativeDistance = segmentEndDistance
        }

        return splits
    }
}

/// A checkpoint is written locally while a run is in progress.
/// If iOS terminates the app, the user can recover the recorded part.
struct ActiveRunSnapshot: Codable {
    let startedAt: Date
    let elapsedSeconds: TimeInterval
    let distanceMeters: Double
    let points: [RoutePoint]
}

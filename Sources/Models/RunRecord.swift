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

struct RunPlaybackSample {
    let coordinate: CLLocationCoordinate2D
    let elapsedSeconds: TimeInterval
    let distanceMeters: Double
    let paceSecondsPerKilometer: Double?
    let speedKilometersPerHour: Double?
    let altitudeMeters: Double
    let pointIndex: Int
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

    var hasPlaybackData: Bool {
        points.count > 1 && points.allSatisfy { $0.elapsedSeconds != nil }
    }

    /// Kilometer markers use the accepted GPS segment distances, not raw coordinate jumps.
    var kilometerMarkers: [KilometerMarker] {
        guard points.count > 1 else { return [] }
        var markers: [KilometerMarker] = []
        var cumulativeDistance = 0.0
        var nextMarkerDistance = 1_000.0

        for index in 1..<points.count {
            let segmentDistance = max(0, points[index].distanceFromPreviousMeters ?? 0)
            guard segmentDistance > 0 else { continue }

            while nextMarkerDistance <= cumulativeDistance + segmentDistance {
                let fraction = (nextMarkerDistance - cumulativeDistance) / segmentDistance
                markers.append(
                    KilometerMarker(
                        kilometer: markers.count + 1,
                        coordinate: RouteGeometry.interpolate(
                            points[index - 1].coordinate,
                            points[index].coordinate,
                            fraction: fraction
                        )
                    )
                )
                nextMarkerDistance += 1_000
            }
            cumulativeDistance += segmentDistance
        }
        return markers
    }

    /// Full kilometre splits, calculated from elapsed workout time so pauses aren't counted.
    var kilometerSplits: [RunSplit] {
        guard points.count > 1,
              points.allSatisfy({ $0.elapsedSeconds != nil }) else { return [] }

        var cumulativeDistance = 0.0
        var nextBoundary = 1_000.0
        var previousBoundaryTime = points.first?.elapsedSeconds ?? 0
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

    /// Returns the route position and the metrics recorded at a playback time.
    func sample(at requestedElapsed: TimeInterval) -> RunPlaybackSample? {
        guard hasPlaybackData,
              let first = points.first,
              let last = points.last,
              let firstElapsed = first.elapsedSeconds,
              let lastElapsed = last.elapsedSeconds else { return nil }

        let target = min(lastElapsed, max(firstElapsed, requestedElapsed))
        var cumulativeDistance = 0.0

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            guard let previousElapsed = previous.elapsedSeconds,
                  let currentElapsed = current.elapsedSeconds else { continue }

            let segmentDistance = max(0, current.distanceFromPreviousMeters ?? 0)
            if target <= currentElapsed {
                let elapsedSpan = currentElapsed - previousElapsed
                let fraction = elapsedSpan > 0
                    ? min(1, max(0, (target - previousElapsed) / elapsedSpan))
                    : 1
                let coordinate = RouteGeometry.interpolate(
                    previous.coordinate,
                    current.coordinate,
                    fraction: fraction
                )
                let distance = cumulativeDistance + segmentDistance * fraction
                let windowStart = max(firstElapsed, target - 30)
                let windowDistance = max(0, distance - distanceMeters(at: windowStart))
                let windowDuration = max(0, target - windowStart)
                let pace = windowDistance >= 5 && windowDuration > 0
                    ? windowDuration / (windowDistance / 1_000)
                    : nil
                let speed = pace.map { 3_600 / $0 }
                let altitude = previous.altitude + (current.altitude - previous.altitude) * fraction

                return RunPlaybackSample(
                    coordinate: coordinate,
                    elapsedSeconds: target,
                    distanceMeters: distance,
                    paceSecondsPerKilometer: pace,
                    speedKilometersPerHour: speed,
                    altitudeMeters: altitude,
                    pointIndex: index
                )
            }
            cumulativeDistance += segmentDistance
        }

        return RunPlaybackSample(
            coordinate: last.coordinate,
            elapsedSeconds: lastElapsed,
            distanceMeters: points.reduce(0) { $0 + ($1.distanceFromPreviousMeters ?? 0) },
            paceSecondsPerKilometer: nil,
            speedKilometersPerHour: nil,
            altitudeMeters: last.altitude,
            pointIndex: points.count - 1
        )
    }

    private func distanceMeters(at elapsed: TimeInterval) -> Double {
        guard points.count > 1 else { return 0 }
        var cumulativeDistance = 0.0

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let segmentDistance = max(0, current.distanceFromPreviousMeters ?? 0)

            guard let previousElapsed = previous.elapsedSeconds,
                  let currentElapsed = current.elapsedSeconds else {
                cumulativeDistance += segmentDistance
                continue
            }

            if elapsed <= currentElapsed {
                let span = currentElapsed - previousElapsed
                let fraction = span > 0
                    ? min(1, max(0, (elapsed - previousElapsed) / span))
                    : 1
                return cumulativeDistance + segmentDistance * fraction
            }
            cumulativeDistance += segmentDistance
        }
        return cumulativeDistance
    }

    /// Fastest continuous segment of the requested distance, based on recorded elapsed time.
    func fastestTime(forDistanceMeters targetDistance: Double) -> TimeInterval? {
        guard targetDistance > 0,
              points.count > 1,
              points.allSatisfy({ $0.elapsedSeconds != nil }) else { return nil }

        var cumulativeDistances = Array(repeating: 0.0, count: points.count)
        for index in 1..<points.count {
            cumulativeDistances[index] = cumulativeDistances[index - 1]
                + (points[index].distanceFromPreviousMeters ?? 0)
        }

        guard (cumulativeDistances.last ?? 0) >= targetDistance else { return nil }

        var bestTime: TimeInterval?
        var endIndex = 1
        for startIndex in 0..<(points.count - 1) {
            guard let startTime = points[startIndex].elapsedSeconds else { continue }
            let target = cumulativeDistances[startIndex] + targetDistance
            endIndex = max(endIndex, startIndex + 1)

            while endIndex < points.count && cumulativeDistances[endIndex] < target {
                endIndex += 1
            }
            guard endIndex < points.count,
                  let beforeTime = points[endIndex - 1].elapsedSeconds,
                  let afterTime = points[endIndex].elapsedSeconds else { continue }

            let lowerDistance = cumulativeDistances[endIndex - 1]
            let upperDistance = cumulativeDistances[endIndex]
            guard upperDistance > lowerDistance else { continue }

            let fraction = min(1, max(0, (target - lowerDistance) / (upperDistance - lowerDistance)))
            let finishTime = beforeTime + fraction * (afterTime - beforeTime)
            let segmentTime = finishTime - startTime
            if segmentTime > 0, bestTime == nil || segmentTime < bestTime! {
                bestTime = segmentTime
            }
        }

        return bestTime
    }
}

/// A checkpoint is written locally while a run is in progress.
/// If iOS terminates the app, the user can recover the recorded part.
struct ActiveRunSnapshot: Codable {
    let workoutID: UUID?
    let startedAt: Date
    let elapsedSeconds: TimeInterval
    let distanceMeters: Double
    let points: [RoutePoint]
}

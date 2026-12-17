import Foundation
import CoreLocation

enum SegmentSource: String, Codable, Sendable {
    case steps, straight, missing, resume
}

struct RoutePoint: Codable, Identifiable, Sendable {
    var id: UUID
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let altitude: Double
    let horizontalAccuracy: Double
    var elapsedSeconds: TimeInterval?
    var distanceFromPreviousMeters: Double?
    var source: SegmentSource?
    var speed: Double?
    var speedAccuracy: Double?

    init(
        location: CLLocation,
        elapsedSeconds: TimeInterval? = nil,
        distanceFromPreviousMeters: Double? = nil
    ) {
        id = UUID()
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        timestamp = location.timestamp
        altitude = location.altitude.isFinite ? location.altitude : 0
        if location.speed.isFinite && location.speed >= 0 { speed = location.speed }
        if location.speedAccuracy.isFinite && location.speedAccuracy >= 0 { speedAccuracy = location.speedAccuracy }
        horizontalAccuracy = location.horizontalAccuracy
        self.elapsedSeconds = elapsedSeconds
        self.distanceFromPreviousMeters = distanceFromPreviousMeters
    }

    func withTrackingMetrics(elapsedSeconds: TimeInterval, distanceFromPreviousMeters: Double,
                             source: SegmentSource? = nil) -> RoutePoint {
        var copy = self
        copy.elapsedSeconds = elapsedSeconds
        copy.distanceFromPreviousMeters = distanceFromPreviousMeters
        copy.source = source
        return copy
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

struct RunningShoe: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let initialKm: Double

    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            name.count <= 100 && (0...100000).contains(initialKm)
    }

    func mileage(in runs: [RunRecord]) -> Double {
        runs.reduce(initialKm) { $1.shoe?.id == id ? $0 + $1.distanceKilometers : $0 }
    }

    static func collection(_ saved: [RunningShoe], runs: [RunRecord]) -> [RunningShoe] {
        var seen = Set<UUID>()
        return (saved + runs.compactMap(\.shoe)).filter { $0.valid && seen.insert($0.id).inserted }
    }
}

struct RunRecord: Codable, Identifiable {
    let id: UUID
    let startedAt: Date
    let duration: TimeInterval
    let distanceMeters: Double
    let points: [RoutePoint]
    var trailingGapMeters: Double? = nil

    var refinementMeters: Double? = nil
    var estimatedPaths: [EstimatedPath]? = nil
    var shoe: RunningShoe? = nil

    // Check bounds before storing external JSON: even finite values can overflow
    // Int conversions or create an unbounded loop generating kilometre markers.
    var isValidForImport: Bool {
        let maximumDistance = 10_000_000.0
        let dateRange = Date.distantPast...Date.distantFuture
        guard shoe?.valid != false, dateRange.contains(startedAt), (0...31_622_400).contains(duration),
              (0...maximumDistance).contains(distanceMeters),
              (0...maximumDistance).contains(trailingGapMeters ?? 0),
              abs(refinementMeters ?? 0) <= maximumDistance else { return false }
        var measured = trailingGapMeters ?? 0
        var previousElapsed = 0.0
        for point in points {
            let segment = point.distanceFromPreviousMeters ?? 0
            guard CLLocationCoordinate2DIsValid(point.coordinate), dateRange.contains(point.timestamp),
                  segment >= 0, point.altitude.isFinite, point.horizontalAccuracy.isFinite else { return false }
            measured += segment
            guard measured <= maximumDistance else { return false }
            if let time = point.elapsedSeconds {
                // Location fixes can lead the timer by up to two seconds.
                guard time >= previousElapsed, time <= duration + 2.1 else { return false }
                previousElapsed = time
            }
        }
        return (estimatedPaths ?? []).allSatisfy { estimate in
            estimate.path.count >= 2 && estimate.path.allSatisfy { CLLocationCoordinate2DIsValid($0.coordinate) }
        }
    }

    var recoveryNote: String? {
        var notes = [String]()
        if let message = points.recoveryNote(trailing: trailingGapMeters) { notes.append(message) }
        if let change = refinementMeters, abs(change) >= 0.5 {
            notes.append(String(format: "Уточнение после финиша: %+.0f м", change))
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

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
        RouteGeometry.kilometerMarkers(for: points)
    }

    /// Full kilometre splits, calculated from elapsed workout time so pauses aren't counted.
    var kilometerSplits: [RunSplit] {
        guard points.count > 1,
              points.allSatisfy({ $0.elapsedSeconds != nil }) else { return [] }

        var cumulativeDistance = 0.0
        var nextBoundary = 1_000.0
        var previousBoundaryTime = (points.first?.distanceFromPreviousMeters ?? 0) > 0 ? 0 : (points.first?.elapsedSeconds ?? 0)
        var splits: [RunSplit] = []

        // Include estimates before the first and after the last fix without
        // fabricating coordinates for these periods.
        for index in 0...points.count {
            let atFinish = index == points.count
            let segmentDistance = (atFinish ? trailingGapMeters : points[index].distanceFromPreviousMeters) ?? 0
            let previousTime = index == 0 ? 0 : (points[index - 1].elapsedSeconds ?? 0)
            let currentTime = atFinish ? duration : (points[index].elapsedSeconds ?? 0)
            guard segmentDistance > 0, currentTime >= previousTime else { continue }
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
        var discontinuities = Array(repeating: 0, count: points.count)
        for index in 1..<points.count {
            discontinuities[index] = discontinuities[index - 1] + (points[index].source == nil ? 0 : 1)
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
                  discontinuities[startIndex] == discontinuities[endIndex],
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
    var trailingGapMeters: Double? = nil
    var plannedPath: [PlannedRouteCoordinate]? = nil
    var targetDistance: Double? = nil
    var intervalPlan: IntervalPlan? = nil
    var intervalProgress: IntervalPlan.Progress? = nil
    var coachWorkout: CoachWorkout? = nil

    var isRestorable: Bool {
        guard (0...10_000_000).contains(targetDistance ?? 0),
              (0...max(0, elapsedSeconds)).contains(intervalProgress?.warmupEnd ?? 0),
              intervalPlan?.isValid != false, coachWorkout?.intervals.isValid != false,
              (0...10_000).contains(coachWorkout?.kilometers ?? 0),
              (plannedPath ?? []).allSatisfy({ CLLocationCoordinate2DIsValid($0.coordinate) }) else { return false }
        return RunRecord(id: workoutID ?? UUID(), startedAt: startedAt, duration: elapsedSeconds,
                         distanceMeters: distanceMeters, points: points,
                         trailingGapMeters: trailingGapMeters).isValidForImport
    }
}

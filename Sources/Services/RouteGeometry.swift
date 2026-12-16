import Foundation
import CoreLocation
import MapKit

struct KilometerMarker: Identifiable {
    let kilometer: Int
    let coordinate: CLLocationCoordinate2D

    var id: Int { kilometer }
}

enum RouteGeometry {
    static func distance(of coordinates: [CLLocationCoordinate2D]) -> Double {
        guard coordinates.count > 1 else { return 0 }
        return zip(coordinates, coordinates.dropFirst()).reduce(0) { total, pair in
            total + CLLocation(latitude: pair.0.latitude, longitude: pair.0.longitude)
                .distance(from: CLLocation(latitude: pair.1.latitude, longitude: pair.1.longitude))
        }
    }

    static func kilometerMarkers(for points: [RoutePoint]) -> [KilometerMarker] {
        guard points.count > 1 else { return [] }
        var markers: [KilometerMarker] = []
        var cumulativeDistance = max(0, points.first?.distanceFromPreviousMeters ?? 0)
        var nextMarkerDistance = (floor(cumulativeDistance / 1_000) + 1) * 1_000

        for index in 1..<points.count {
            let segmentDistance = max(0, points[index].distanceFromPreviousMeters ?? 0)
            guard segmentDistance > 0 else { continue }

            while nextMarkerDistance <= cumulativeDistance + segmentDistance {
                if points[index].source != nil {
                    nextMarkerDistance += 1_000
                    continue
                }
                let fraction = (nextMarkerDistance - cumulativeDistance) / segmentDistance
                markers.append(
                    KilometerMarker(
                        kilometer: Int(nextMarkerDistance / 1_000),
                        coordinate: interpolate(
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

    static func kilometerMarkers(
        for coordinates: [CLLocationCoordinate2D]
    ) -> [KilometerMarker] {
        guard coordinates.count > 1 else { return [] }

        var markers: [KilometerMarker] = []
        var cumulativeDistance = 0.0
        var nextMarkerDistance = 1_000.0

        for index in 1..<coordinates.count {
            let start = coordinates[index - 1]
            let end = coordinates[index]
            let startLocation = CLLocation(latitude: start.latitude, longitude: start.longitude)
            let endLocation = CLLocation(latitude: end.latitude, longitude: end.longitude)
            let segmentDistance = startLocation.distance(from: endLocation)
            guard segmentDistance > 0 else { continue }

            while nextMarkerDistance <= cumulativeDistance + segmentDistance {
                let fraction = (nextMarkerDistance - cumulativeDistance) / segmentDistance
                markers.append(
                    KilometerMarker(
                        kilometer: markers.count + 1,
                        coordinate: interpolate(start, end, fraction: fraction)
                    )
                )
                nextMarkerDistance += 1_000
            }
            cumulativeDistance += segmentDistance
        }

        return markers
    }

    static func interpolate(
        _ start: CLLocationCoordinate2D,
        _ end: CLLocationCoordinate2D,
        fraction: Double
    ) -> CLLocationCoordinate2D {
        let t = min(1, max(0, fraction))
        return CLLocationCoordinate2D(
            latitude: start.latitude + (end.latitude - start.latitude) * t,
            longitude: start.longitude + (end.longitude - start.longitude) * t
        )
    }

    /// Simplifies a hand-drawn line while preserving its shape and endpoints.
    static func simplify(
        _ coordinates: [CLLocationCoordinate2D],
        toleranceMeters: Double = 35
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > 2 else { return coordinates }

        let points = coordinates.map(MKMapPoint.init)
        let latitude = coordinates.map(\.latitude).reduce(0, +) / Double(coordinates.count)
        let tolerance = toleranceMeters / MKMetersPerMapPointAtLatitude(latitude)
        var keep = Set([0, points.count - 1])

        func simplifyRange(_ first: Int, _ last: Int) {
            guard last > first + 1 else { return }
            var greatestDistance = 0.0
            var greatestIndex: Int?

            for index in (first + 1)..<last {
                let distance = perpendicularDistance(points[index], from: points[first], to: points[last])
                if distance > greatestDistance {
                    greatestDistance = distance
                    greatestIndex = index
                }
            }

            if greatestDistance > tolerance, let split = greatestIndex {
                keep.insert(split)
                simplifyRange(first, split)
                simplifyRange(split, last)
            }
        }

        simplifyRange(0, points.count - 1)
        return keep.sorted().map { coordinates[$0] }
    }

    /// Caps the number of routing requests while retaining the first and last points.
    static func cappedWaypoints(
        _ coordinates: [CLLocationCoordinate2D],
        maximumCount: Int = 7
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > maximumCount, maximumCount >= 2 else { return coordinates }
        return (0..<maximumCount).map { index in
            let sourceIndex = Int(
                (Double(index) * Double(coordinates.count - 1) / Double(maximumCount - 1)).rounded()
            )
            return coordinates[sourceIndex]
        }
    }

    private static func perpendicularDistance(
        _ point: MKMapPoint,
        from start: MKMapPoint,
        to end: MKMapPoint
    ) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        guard dx != 0 || dy != 0 else {
            return hypot(point.x - start.x, point.y - start.y)
        }

        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / (dx * dx + dy * dy)))
        let projectionX = start.x + t * dx
        let projectionY = start.y + t * dy
        return hypot(point.x - projectionX, point.y - projectionY)
    }
}

import Foundation
import CoreLocation
import MapKit

// A display-only hypothesis. Never used for distance, records, playback or export.
struct EstimatedPath: Codable, Identifiable, Sendable {
    let id: UUID
    let path: [PlannedRouteCoordinate]

    static func matches(points: [RoutePoint], plan: [PlannedRouteCoordinate]) -> [Self] {
        guard points.count > 1, (2...20_000).contains(plan.count) else { return [] }
        let route = plan.map { MKMapPoint($0.coordinate) }
        var offsets = [0.0]
        for i in 1..<route.count {
            offsets.append(offsets[i - 1] + route[i - 1].distance(to: route[i]))
        }

        func locate(_ p: RoutePoint) -> (index: Int, meters: Double)? {
            guard p.horizontalAccuracy <= 12 else { return nil }
            let point = MKMapPoint(p.coordinate)
            var found: [(index: Int, meters: Double, error: Double)] = []
            for index in 1..<route.count {
                let a = route[index - 1], b = route[index]
                let dx = b.x - a.x, dy = b.y - a.y
                let squared = dx * dx + dy * dy
                guard squared > 0 else { continue }
                let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / squared))
                let projected = MKMapPoint(x: a.x + dx * t, y: a.y + dy * t)
                let error = projected.distance(to: point)
                guard error <= 12 else { continue }
                let offset = offsets[index - 1] + t * (offsets[index] - offsets[index - 1])
                found.append((index, offset, error))
            }
            guard let best = found.min(by: { $0.error < $1.error }),
                  !found.contains(where: { abs($0.meters - best.meters) > 25 }) else { return nil }
            return (best.index, best.meters)
        }

        var paths = [Self]()
        for i in 1..<points.count where points[i].source == .steps {
            let from = points[i - 1], to = points[i]
            let duration = to.timestamp.timeIntervalSince(from.timestamp)
            guard duration > DistanceFilter.gapSeconds, duration <= 180,
                  let seconds = to.elapsedSeconds, let previous = from.elapsedSeconds,
                  abs((seconds - previous) - duration) < 0.2,
                  let meters = to.distanceFromPreviousMeters, meters >= 30,
                  let a = locate(from), let b = locate(to), b.meters > a.meters,
                  abs((b.meters - a.meters) - meters) <= 0.15 * meters else { continue }
            let trace = [PlannedRouteCoordinate(from.coordinate)] +
                Array(plan[a.index..<b.index]) + [PlannedRouteCoordinate(to.coordinate)]
            paths.append(Self(id: to.id, path: trace))
        }
        return paths
    }
}

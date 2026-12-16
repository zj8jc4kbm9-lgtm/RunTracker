import Foundation
import CoreLocation

struct DownloadedArea {
    let south, west, north, east: Double

    func contains(_ point: CLLocationCoordinate2D, inset: Double) -> Bool {
        let lat = inset / 111_000
        let lon = lat / max(0.05, cos(point.latitude * .pi / 180))
        return point.latitude >= south + lat && point.latitude <= north - lat &&
            point.longitude >= west + lon && point.longitude <= east - lon
    }
}

struct MapSelection {
    var covered = false
    mutating func update(_ location: CLLocationCoordinate2D?, areas: [DownloadedArea]) {
        guard let location else { covered = false; return }
        // Avoid flipping providers repeatedly while moving along a pack edge.
        let margin = covered ? 0.0 : 20.0
        covered = areas.contains { $0.contains(location, inset: margin) }
    }

    func offline(mode: String, connected: Bool) -> Bool {
        switch mode {
        case "offline": return true
        case "online": return false
        default: return covered || !connected
        }
    }
}

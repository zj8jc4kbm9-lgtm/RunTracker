import Foundation

enum GPXExporter {
    enum ExportError: LocalizedError {
        case noRoute

        var errorDescription: String? {
            switch self {
            case .noRoute:
                return "В этой тренировке нет GPS-точек для экспорта."
            }
        }
    }

    static func export(_ run: RunRecord) throws -> URL {
        guard !run.points.isEmpty else {
            throw ExportError.noRoute
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "ru_RU")
        displayFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        let dateName = displayFormatter.string(from: run.startedAt)
        let runName = "Пробежка — \(dateName)"
        let safeName = xmlEscaped(runName)

        let trackPoints = run.points.enumerated().map { index, point in
            let latitude = decimal(point.latitude)
            let longitude = decimal(point.longitude)
            let elevation = decimal(point.altitude)
            let timestamp = formatter.string(from: point.timestamp)

            let boundary = index > 0 && point.source != nil ? "    </trkseg>\n    <trkseg>\n" : ""
            return boundary + """
                    <trkpt lat="\(latitude)" lon="\(longitude)">
                        <ele>\(elevation)</ele>
                        <time>\(timestamp)</time>
                    </trkpt>
            """
        }.joined(separator: "\n")

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1"
             creator="RunTracker"
             xmlns="http://www.topografix.com/GPX/1/1"
             xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
             xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
          <metadata>
            <name>\(safeName)</name>
            <time>\(formatter.string(from: run.startedAt))</time>
          </metadata>
          <trk>
            <name>\(safeName)</name>
            <type>running</type>
            <trkseg>
        \(trackPoints)
            </trkseg>
          </trk>
        </gpx>
        """

        let fileName = "RunTracker-\(Int(run.startedAt.timeIntervalSince1970)).gpx"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try Data(xml.utf8).write(to: fileURL, options: [.atomic])
        return fileURL
    }

    private static func decimal(_ value: Double) -> String {
        String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func xmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

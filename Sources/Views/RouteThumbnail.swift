import SwiftUI
import CoreLocation

struct RouteThumbnail: View {
    let sections: [[CLLocationCoordinate2D]]
    var body: some View {
        Canvas { context, size in
            let points = sections.flatMap { $0 }
            guard let start = points.first else { return }
            let cosLat = max(0.01, cos(start.latitude * .pi / 180))
            let xs = points.map { ($0.longitude - start.longitude) * cosLat }
            let ys = points.map { start.latitude - $0.latitude }
            let left = xs.min() ?? 0, top = ys.min() ?? 0
            let width = (xs.max() ?? 0) - left, height = (ys.max() ?? 0) - top
            let factor = min(size.width, size.height) / max(0.000001, width, height)
            var path = Path()
            var index = 0
            for line in sections {
                for j in line.indices {
                    let p = CGPoint(x: size.width / 2 + (xs[index] - left - width / 2) * factor,
                                    y: size.height / 2 + (ys[index] - top - height / 2) * factor)
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    index += 1
                }
            }
            context.stroke(path, with: .color(.runAccent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .overlay {
            if sections.isEmpty { Image(systemName: "figure.run").foregroundStyle(Color.runAccent) }
        }
        .padding(9).frame(width: 56, height: 56)
        .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }
}

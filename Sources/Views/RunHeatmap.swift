import SwiftUI
import MapKit

struct RunHeatmap: View {
    let runs: [RunRecord]
    @State private var camera: MapCameraPosition = .automatic
    @State private var limit = 30
    private var displayed: [RunRecord] { Array(runs.filter { $0.points.count > 1 }.prefix(limit)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Карта пробежек", systemImage: "map").font(.headline)
            Picker("Пробежки", selection: $limit) {
                Text("10").tag(10); Text("30").tag(30); Text("100").tag(100)
            }.pickerStyle(.segmented)
            Map(position: $camera) {
                ForEach(displayed) { run in
                    let lines = run.points.recordedLines
                    ForEach(lines.indices, id: \.self) { index in
                        MapPolyline(coordinates: lines[index])
                            .stroke(Color.runAccent.opacity(0.35), lineWidth: 5)
                    }
                }
            }.frame(height: 270).clipShape(RoundedRectangle(cornerRadius: 22))
            .onChange(of: limit) { _, _ in camera = .automatic }
            Text("Наложение маршрутов последних \(displayed.count) тренировок. Повторяющиеся участки становятся ярче.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }
}

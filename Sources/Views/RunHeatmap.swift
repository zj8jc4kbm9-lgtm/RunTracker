import SwiftUI
import MapKit

struct RunWorld: View {
    let runs: [RunRecord]
    @State private var period = 0
    @State private var routes: [WorldRoute] = []
    @State private var loading = true
    @State private var expanded = false

    private struct WorldRoute: Identifiable {
        let id: UUID
        let date: Date
        let km: Double
        let lines: [[CLLocationCoordinate2D]]
    }
    private var visible: [WorldRoute] {
        guard period > 0 else { return routes }
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: 1 - period, to: calendar.startOfDay(for: Date())) ?? .distantPast
        return routes.filter { $0.date >= start && $0.date <= Date() }
    }

    var body: some View {
        VStack(spacing: 12) {
            Button { expanded = true } label: {
                HStack {
                    Label("Карта пробежек", systemImage: "map").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
            }
            mapContent(interactive: false)
                .frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay {
                    Button { expanded = true } label: {
                        Color.clear.contentShape(Rectangle())
                    }.accessibilityLabel("Развернуть карту пробежек")
                }
            summary
        }
        .padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .task(id: runs.map(\.id)) {
            loading = true
            let job = Task.detached(priority: .utility) { [runs] in
                var result: [WorldRoute] = []
                for run in runs {
                    if Task.isCancelled { break }
                    let paths = run.points.recordedLines.map { RouteGeometry.simplify($0, toleranceMeters: 3) }
                    if paths.isEmpty { continue }
                    result.append(WorldRoute(id: run.id, date: run.startedAt, km: run.distanceKilometers, lines: paths))
                }
                return result
            }
            let value = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            routes = value
            loading = false
        }
        .fullScreenCover(isPresented: $expanded) {
            NavigationStack {
                mapContent(interactive: true)
                    .safeAreaInset(edge: .bottom) {
                        VStack(spacing: 12) {
                            summary
                            Picker("Период", selection: $period) {
                                Text("30 дней").tag(30)
                                Text("90 дней").tag(90)
                                Text("Год").tag(365)
                                Text("Всё").tag(0)
                            }.pickerStyle(.segmented)
                        }.padding().background(.regularMaterial)
                    }
                    .navigationTitle("Карта пробежек")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Готово") { expanded = false } }
                    }
            }
        }
    }

    private var summary: some View {
        let items = visible
        return HStack {
            Text("Пробежек на карте · \(items.count)")
            Spacer()
            Text(String(format: "%.1f км", items.reduce(0) { $0 + $1.km })).bold().monospacedDigit()
        }.font(.subheadline)
    }

    @ViewBuilder private func mapContent(interactive: Bool) -> some View {
        let items = visible
        if loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if items.isEmpty {
            ContentUnavailableView("Нет маршрутов", systemImage: "map",
                                   description: Text("Здесь появятся пробежки с записанным путём."))
        } else {
            Map(interactionModes: interactive ? .all : []) {
                ForEach(items) { route in
                    ForEach(route.lines.indices, id: \.self) { i in
                        MapPolyline(coordinates: route.lines[i])
                            .stroke(Color.runPanel, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: route.lines[i])
                            .stroke(Color.runAccent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .id(period)
        }
    }
}

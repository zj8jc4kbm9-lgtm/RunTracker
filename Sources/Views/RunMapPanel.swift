import SwiftUI
import MapKit

struct RunMapPanel: View {
    @ObservedObject var tracker: LocationTrackingManager
    @ObservedObject var locationService: SharedLocationService
    @ObservedObject var networkMonitor: NetworkMonitor
    let selectedRoute: PlannedRoute?
    @Binding var showOfflineMaps: Bool
    let mapHeight: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @AppStorage("runMapMode") private var runMapMode = "automatic"
    @State private var centerRequest = 0
    @State private var viewport = RunViewport()
    @State private var selection = MapSelection()
    @State private var areas: [DownloadedArea] = []
    @State private var runMapPosition = MapCameraPosition.userLocation(
        followsHeading: false,
        fallback: .automatic
    )

    private var isOfflineMapActive: Bool {
        selection.offline(mode: runMapMode, connected: networkMonitor.isConnected)
    }

    private var position: CLLocationCoordinate2D? {
        if tracker.isTracking, !tracker.isPaused, let last = tracker.points.last { return last.coordinate }
        return locationService.coordinate
    }

    private var plannedCoordinates: [CLLocationCoordinate2D] {
        let path = tracker.isTracking ? tracker.plannedPath : (selectedRoute?.coordinates ?? [])
        return path.map(\.coordinate)
    }

    private var needsSketch: Bool {
        isOfflineMapActive && !selection.covered
    }

    private var mapStatus: String {
        if isOfflineMapActive {
            if selection.covered { return "Скачанная карта" }
            return position == nil ? "Ожидаем координаты" : "Трек без карты"
        }
        return networkMonitor.isConnected ? "Онлайн" : "Нет сети · выбран онлайн"
    }

    private var mapModeTitle: String {
        switch runMapMode {
        case "offline": return "Офлайн"
        case "online": return "Онлайн"
        default: return "Авто"
        }
    }

    private var mapModeIcon: String {
        switch runMapMode {
        case "offline": return "map.fill"
        case "online": return "globe"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                GPSStatus(tracker: tracker, preview: locationService)
                Menu {
                    Text("Режим: " + mapModeTitle)
                    Button { showOfflineMaps = true } label: {
                        Label("Офлайн-карты", systemImage: "square.and.arrow.down")
                    }
                    Divider()
                    Text("В авто сначала используем скачанную карту. Смена карты не прерывает запись GPS.")
                    Button {
                        runMapMode = "automatic"
                    } label: {
                        Label("Автоматически", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Button {
                        runMapMode = "online"
                    } label: {
                        Label("Всегда онлайн", systemImage: "globe")
                    }
                    Button {
                        runMapMode = "offline"
                    } label: {
                        Label("Всегда офлайн", systemImage: "map.fill")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mapModeIcon)
                        Text(mapStatus)
                        Image(systemName: "chevron.down").font(.caption2)
                    }.font(.caption.weight(.semibold)).frame(minHeight: 44)
                }
                .accessibilityLabel("Режим карты").accessibilityValue(mapModeTitle + ", " + mapStatus)
            }
            .font(.subheadline)

            if needsSketch {
                LocalTrackSketch(points: tracker.points, planned: plannedCoordinates,
                                 center: position, lost: tracker.signalLost)
                    .frame(height: mapHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            } else if isOfflineMapActive {
                GeometryReader { geometry in
                    OfflineRunMap(viewport: viewport, width: Double(geometry.size.width),
                                  centerRequest: centerRequest, lines: tracker.points.recordedLines,
                                  planned: plannedCoordinates, location: position)
                }
                .frame(height: mapHeight).clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topTrailing) {
                    Button { centerRequest += 1 } label: {
                        Image(systemName: "location.fill")
                            .frame(width: 44, height: 44)
                            .runGlassCircle()
                    }
                    .accessibilityLabel("Моё местоположение")
                    .padding(12)
                }
            } else {
                Map(position: $runMapPosition) {
                    let path = plannedCoordinates
                    if path.count > 1 {
                        MapPolyline(coordinates: path)
                            .stroke(.gray, style: StrokeStyle(lineWidth: 4, dash: [7, 5]))
                    }
                    if let userCoordinate = position {
                        Annotation("", coordinate: userCoordinate, anchor: .center) {
                            UserLocationMapDot()
                        }
                    }

                    let lines = tracker.points.recordedLines
                    ForEach(lines.indices, id: \.self) { index in
                        MapPolyline(coordinates: lines[index])
                            .stroke(.black.opacity(0.55), lineWidth: 10)
                        MapPolyline(coordinates: lines[index])
                            .stroke(Color.runAccent, lineWidth: 4)
                    }

                    ForEach(RouteGeometry.kilometerMarkers(for: tracker.points)) { marker in
                        Annotation("\(marker.kilometer) км", coordinate: marker.coordinate, anchor: .center) {
                            KilometerMapBadge(kilometer: marker.kilometer)
                        }
                    }
                }
                .mapStyle(satelliteMapEnabled ? .imagery : .standard)
                .onAppear {
                    if let region = viewport.region { runMapPosition = .region(region) }
                }
                .onMapCameraChange(frequency: .onEnd) { viewport.region = $0.region }

                .frame(height: mapHeight)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topTrailing) {
                    VStack(spacing: 8) {
                        MapLayerPicker(isSatellite: $satelliteMapEnabled)
                        Button {
                            if let point = position {
                                runMapPosition = .region(MKCoordinateRegion(center: point, latitudinalMeters: 1200, longitudinalMeters: 1200))
                            }
                        } label: {
                            Image(systemName: "location.fill")
                                .frame(width: 44, height: 44)
                                .runGlassCircle()
                        }
                        .accessibilityLabel("Моё местоположение")
                    }.padding(12)
                }
            }
        }
        .task(id: showOfflineMaps) {
            guard !showOfflineMaps else { return }
            while !Task.isCancelled {
                areas = RunViewport.downloadedAreas()
                selection.update(position, areas: areas)
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
        .onChange(of: tracker.points.last?.id) { _, _ in
            selection.update(position, areas: areas)
        }
        .onChange(of: locationService.lastUpdatedAt) { _, _ in
            selection.update(position, areas: areas)
        }
    }
}


// Local north-up view. No tile server, geocoder or routing request.
private struct LocalTrackSketch: View {
    let points: [RoutePoint]
    let planned: [CLLocationCoordinate2D]
    let center: CLLocationCoordinate2D?
    let lost: Bool
    @State private var spacing = 100.0

    var body: some View {
        ZStack {
            Color(white: 0.1)
            if let center {
                Canvas { context, size in
                    let origin = MKMapPoint(center)
                    let scale = 56.0 / spacing
                    let factor = MKMetersPerMapPointAtLatitude(center.latitude) * scale
                    func project(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
                        let map = MKMapPoint(coordinate)
                        var dx = map.x - origin.x
                        let world = MKMapRect.world.size.width
                        if abs(dx) > world / 2 { dx += dx > 0 ? -world : world }
                        return CGPoint(x: size.width / 2 + CGFloat(dx * factor),
                                       y: size.height / 2 + CGFloat((map.y - origin.y) * factor))
                    }
                    var grid = Path()
                    for x in stride(from: (size.width / 2).truncatingRemainder(dividingBy: 56), to: size.width, by: 56) {
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for y in stride(from: (size.height / 2).truncatingRemainder(dividingBy: 56), to: size.height, by: 56) {
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    context.stroke(grid, with: .color(.white.opacity(0.1)), lineWidth: 1)
                    var guide = Path()
                    for (i, c) in planned.enumerated() {
                        if i == 0 { guide.move(to: project(c)) } else { guide.addLine(to: project(c)) }
                    }
                    context.stroke(guide, with: .color(.white.opacity(0.65)),
                                   style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    var trace = Path()
                    for (i, point) in points.enumerated() {
                        let p = project(point.coordinate)
                        if i == 0 || point.source != nil { trace.move(to: p) }
                        else { trace.addLine(to: p) }
                    }
                    context.stroke(trace, with: .color(Color.runAccent),
                                   style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                Circle().fill(lost ? Color.orange : Color.runAccent)
                    .frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                VStack {
                    HStack {
                        Text(lost ? "Последняя точка GPS" : "↑ Север")
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Text("Клетка · \(Int(spacing)) м")
                        Spacer()
                        Button { spacing = min(800, spacing * 2) } label: {
                            Image(systemName: "minus").frame(width: 44, height: 44)
                        }.accessibilityLabel("Отдалить").disabled(spacing >= 800)
                        Button { spacing = max(25, spacing / 2) } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                        }.accessibilityLabel("Приблизить").disabled(spacing <= 25)
                    }
                }.font(.caption.bold()).foregroundStyle(.white).padding(10)
            } else {
                Label("Ожидаем координаты GPS", systemImage: "location")
                    .font(.subheadline).foregroundStyle(.white)
            }
        }
    }
}

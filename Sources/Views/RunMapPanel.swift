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

    private var mapStatus: String {
        if isOfflineMapActive {
            if selection.covered { return "Скачанная карта" }
            return position == nil ? "Ожидаем координаты" : "Нет скачанной карты участка"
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

            if isOfflineMapActive {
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

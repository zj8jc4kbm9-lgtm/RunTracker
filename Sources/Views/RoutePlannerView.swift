import SwiftUI
import MapKit
import CoreLocation

struct RoutePlannerView: View {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @ObservedObject var store: PlannedRouteStore
    @ObservedObject var locationService: SharedLocationService
    @AppStorage("runTrackerSatelliteMap") private var satellite = false
    @State private var saved = false
    @State private var camera = MapCameraPosition.userLocation(followsHeading: false, fallback: .automatic)
    @State private var sections: [[CLLocationCoordinate2D]] = []
    @State private var drawing: [CLLocationCoordinate2D] = []
    @State private var drawMode = false
    @State private var manualMode = false
    @State private var pendingManual: [CLLocationCoordinate2D] = []
    @State private var manualFallbackReason: String?
    @State private var busy = false
    @State private var name = ""
    @State private var naming = false
    @State private var centered = false

    private var coordinates: [CLLocationCoordinate2D] { sections.flatMap { $0 } }
    private var preview: [CLLocationCoordinate2D] { coordinates + drawing }
    private var distance: Double { RouteGeometry.distance(of: preview) }

    var body: some View {
        NavigationStack {
            Group {
                if saved { savedList } else { builder }
            }
            .animation(reducedMotion ? nil : .smooth(duration: 0.26), value: saved)
            .safeAreaInset(edge: .bottom) {
                if let message = store.errorMessage {
                    HStack {
                        Text(message).font(.footnote)
                        Spacer()
                        Button("Закрыть") { store.errorMessage = nil }
                    }.padding().background(.regularMaterial)
                }
            }
            .toolbar(saved ? .visible : .hidden, for: .navigationBar)
            .navigationTitle("Маршруты")
            .navigationBarTitleDisplayMode(.inline)
        }
        .confirmationDialog(
            "Привязка к пешеходным дорогам",
            isPresented: Binding(get: { manualFallbackReason != nil }, set: {
                if !$0 { manualFallbackReason = nil }
            }),
            titleVisibility: .visible
        ) {
            Button("Добавить вручную") { sections.append(pendingManual); pendingManual = [] }
            Button("Отмена", role: .cancel) { pendingManual = [] }
        } message: { Text(manualFallbackReason ?? "") }
        .alert("Название маршрута", isPresented: $naming) {
            TextField("Название", text: $name)
            Button("Сохранить") {
                guard store.add(name: name, distanceMeters: RouteGeometry.distance(of: coordinates), coordinates: coordinates) else { return }
                sections = []; drawing = []; name = ""; drawMode = false; saved = true
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var builder: some View {
        MapReader { proxy in
            ZStack {
                Map(position: $camera) {
                    if let location = locationService.coordinate {
                        Annotation("", coordinate: location) { UserLocationMapDot() }
                    }
                    if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates).stroke(.black.opacity(0.65), lineWidth: 7)
                        MapPolyline(coordinates: coordinates).stroke(Color.runAccent, lineWidth: 4)
                    }
                    if drawing.count > 1 {
                        MapPolyline(coordinates: drawing).stroke(.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(Array(sections.enumerated()), id: \.offset) { item in
                        if let point = item.element.last {
                            Annotation("", coordinate: point, anchor: .center) {
                                Circle().fill(.white).frame(width: 11, height: 11)
                                    .overlay(Circle().stroke(.black, lineWidth: 2))
                            }
                        }
                    }
                    ForEach(RouteGeometry.kilometerMarkers(for: preview)) { marker in
                        Annotation("", coordinate: marker.coordinate, anchor: .center) {
                            KilometerMapBadge(kilometer: marker.kilometer)
                        }
                    }
                }
                .mapStyle(satellite ? .imagery : .standard)
                .onTapGesture { point in
                    guard !busy, !drawMode, let coordinate = proxy.convert(point, from: .local) else { return }
                    appendPoint(coordinate)
                }
                if drawMode && !busy {
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard let coordinate = proxy.convert(value.location, from: .local) else { return }
                                if let last = drawing.last, RouteGeometry.distance(of: [last, coordinate]) < 1 { return }
                                drawing.append(coordinate)
                            }
                            .onEnded { value in
                                if let end = proxy.convert(value.location, from: .local) { drawing.append(end) }
                                let line = drawing
                                drawMode = false
                                if line.count < 2 { drawing = []; if let point = line.first { appendPoint(point) }; return }
                                var anchors = RouteGeometry.simplify(line, toleranceMeters: 8)
                                if anchors.count > 15 { anchors = RouteGeometry.cappedWaypoints(anchors, maximumCount: 15) }
                                beginAppend(manualMode ? line : anchors, originalLine: line)
                            })
                }
                VStack {
                    HStack {
                        Button { saved = true } label: { Label("Сохранённые", systemImage: "bookmark") }
                            .buttonStyle(.bordered)
                            .disabled(busy)
                        Spacer()
                        MapLayerPicker(isSatellite: $satellite)
                    }
                    HStack {
                        Spacer()
                        Button { center() } label: {
                            Image(systemName: "location.fill").frame(width: 44, height: 44)
                                .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 12))
                        }.foregroundStyle(.white)
                        .accessibilityLabel("Моё местоположение")
                    }
                    Spacer()
                    panel
                }
                .padding(14)
            }
        }
        .onAppear { if !centered, locationService.coordinate != nil { center(); centered = true } }
        .onChange(of: locationService.lastUpdatedAt) { _, _ in
            if !centered, locationService.coordinate != nil { center(); centered = true }
        }
    }

    private func center() {
        guard let point = locationService.coordinate else { return }
        camera = .region(MKCoordinateRegion(center: point, latitudinalMeters: 1800, longitudinalMeters: 1800))
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Дистанция").font(.caption).foregroundStyle(.secondary)
                    Text(String(format: "%.2f км", distance / 1000)).font(.title.bold()).monospacedDigit()
                }
                Spacer()
                if busy { ProgressView() }
                Button { if !sections.isEmpty { sections.removeLast() }; drawing = [] } label: { Image(systemName: "arrow.uturn.backward").frame(width: 34, height: 34) }
                    .disabled(sections.isEmpty || busy)
                Button { sections = []; drawing = []; drawMode = false } label: { Image(systemName: "trash").frame(width: 34, height: 34) }
                    .disabled(sections.isEmpty || busy)
            }
            Text(busy ? "Привязка к дорогам…" : drawMode ? "Проведи пальцем по пути" : "Добавь точку или нарисуй следующий участок")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Построение", selection: $manualMode) {
                Text("По дорогам").tag(false)
                Text("Вручную").tag(true)
            }.pickerStyle(.segmented).disabled(busy)
            HStack {
                Button { drawMode.toggle(); drawing = [] } label: {
                    Label(drawMode ? "Перемещать" : "Рисовать", systemImage: drawMode ? "hand.draw" : "pencil")
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }.buttonStyle(.bordered).disabled(busy)
                Button { name = ""; naming = true } label: {
                    Text("Сохранить").frame(maxWidth: .infinity).padding(.vertical, 8)
                }.buttonStyle(.borderedProminent).tint(.runAccent).foregroundStyle(.black)
                    .disabled(busy || coordinates.count < 2)
            }
        }
        .padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var savedList: some View {
        List {
            Button { saved = false } label: { Label("Конструктор", systemImage: "plus") }
            ForEach(store.routes) { route in
                NavigationLink { PlannedRouteDetailView(route: route, locationService: locationService) } label: {
                    HStack(spacing: 12) {
                        RouteThumbnail(sections: [route.coordinates.map(\.coordinate)])
                        VStack(alignment: .leading) {
                            Text(route.name).font(.headline)
                            Text(String(format: "%.2f км", route.distanceKilometers))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }.onDelete(perform: store.delete)
        }
    }

    private func appendPoint(_ point: CLLocationCoordinate2D) {
        if sections.isEmpty { sections = [[point]]; return }
        beginAppend([point])
    }

    private func beginAppend(_ points: [CLLocationCoordinate2D], originalLine: [CLLocationCoordinate2D]? = nil) {
        guard !busy, !points.isEmpty else { return }
        var anchors = points
        var fallback = originalLine ?? points
        if let end = coordinates.last {
            anchors.insert(end, at: 0)
            fallback.insert(end, at: 0)
        }
        guard anchors.count > 1 else { drawing = []; return }
        if manualMode { sections.append(anchors); drawing = []; return }
        busy = true
        Task { await appendRoute(anchors, fallback: fallback) }
    }

    @MainActor private func appendRoute(_ anchors: [CLLocationCoordinate2D], fallback: [CLLocationCoordinate2D]) async {
        defer { busy = false; drawing = [] }
        var result: [CLLocationCoordinate2D] = [anchors[0]]
        do {
            for target in anchors.dropFirst() {
                guard let source = result.last else { continue }
                if RouteGeometry.distance(of: [source, target]) < 2 { continue }
                let request = MKDirections.Request()
                request.source = MKMapItem(placemark: MKPlacemark(coordinate: source))
                request.destination = MKMapItem(placemark: MKPlacemark(coordinate: target))
                request.transportType = .walking
                request.requestsAlternateRoutes = true
                let response = try await MKDirections(request: request).calculate()
                guard let route = response.routes.min(by: { $0.distance < $1.distance }) else {
                    throw NSError(domain: "Route", code: 1)
                }
                let direct = RouteGeometry.distance(of: [source, target])
                if route.distance > max(direct * 2.5, direct + 100) {
                    pendingManual = fallback
                    manualFallbackReason = "Пешеходный путь слишком длинный. Можно добавить участок без привязки к дорогам."
                    return
                }
                var segment = Array(repeating: CLLocationCoordinate2D(), count: route.polyline.pointCount)
                route.polyline.getCoordinates(&segment, range: NSRange(location: 0, length: segment.count))
                result.append(contentsOf: segment)
            }
            if result.count > 1 { sections.append(result) }
        } catch {
            pendingManual = fallback
            manualFallbackReason = "Пешеходный путь недоступен. Можно добавить участок без привязки к дорогам."
        }
    }
}

private struct PlannedRouteDetailView: View {
    let route: PlannedRoute
    @ObservedObject var locationService: SharedLocationService

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var showOfflineMapDownload = false
    @State private var showOfflinePreview = false
    @State private var offlineViewport = RunViewport()

    private var coordinates: [CLLocationCoordinate2D] {
        route.coordinates.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Group {
                    if showOfflinePreview {
                        GeometryReader { geometry in
                            OfflineRunMap(
                                viewport: offlineViewport, width: Double(geometry.size.width),
                                centerRequest: 0, lines: [coordinates], planned: [],
                                location: locationService.coordinate, height: 420
                            )
                        }
                    } else {
                        onlineMap
                    }
                }
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                Toggle("Офлайн-карта", isOn: $showOfflinePreview)

                routeDetails
            }
            .padding()
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard coordinates.count >= 2 else { return }
            let rect = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
            cameraPosition = .rect(rect)
            var region = MKCoordinateRegion(rect)
            region.span.latitudeDelta = max(0.005, region.span.latitudeDelta * 1.25)
            region.span.longitudeDelta = max(0.005, region.span.longitudeDelta * 1.25)
            offlineViewport.region = region
        }
        .sheet(isPresented: $showOfflineMapDownload) {
            NavigationStack {
                OfflineMapsView(route: route)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Готово") { showOfflineMapDownload = false }
                        }
                    }
            }
        }
    }

    private var onlineMap: some View {
        Map(position: $cameraPosition) {
            if let userCoordinate = locationService.coordinate {
                Annotation("", coordinate: userCoordinate, anchor: .center) {
                    UserLocationMapDot()
                }
            }

            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates)
                    .stroke(.black.opacity(0.55), lineWidth: 10)
                MapPolyline(coordinates: coordinates)
                    .stroke(Color.runAccent, lineWidth: 4)
            }

            if let first = coordinates.first {
                Annotation("Старт", coordinate: first, anchor: .center) {
                    RouteEndpointMapDot(label: "S", color: .green)
                }
            }
            if let last = coordinates.last, coordinates.count > 1 {
                Annotation("Финиш", coordinate: last, anchor: .center) {
                    RouteEndpointMapDot(label: "F", color: .red)
                }
            }

            ForEach(route.kilometerMarkers) { marker in
                Annotation("\(marker.kilometer) км", coordinate: marker.coordinate, anchor: .center) {
                    KilometerMapBadge(kilometer: marker.kilometer)
                }
            }
        }
        .mapStyle(satelliteMapEnabled ? .imagery : .standard)
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .overlay(alignment: .topTrailing) {
            MapLayerPicker(isSatellite: $satelliteMapEnabled)
                .padding(12)
        }
    }

    private var routeDetails: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Расстояние")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.2f км", route.distanceKilometers))
                        .font(.title2.bold().monospacedDigit())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text("Километровые отметки")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(route.kilometerMarkers.count)")
                        .font(.title2.bold().monospacedDigit())
                }
            }
            .padding()
            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))

            Button {
                showOfflineMapDownload = true
            } label: {
                Label("Скачать офлайн-карту маршрута", systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.runAccent)
            .foregroundStyle(.black)

            Text("Сохранён \(route.createdAt.formatted(date: .long, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
    }
}

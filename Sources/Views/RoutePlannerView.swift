import SwiftUI
import MapKit
import CoreLocation

private enum RoutePlannerSection: String, CaseIterable {
    case build = "Построить"
    case saved = "Сохранённые"
}

struct RoutePlannerView: View {
    @ObservedObject var store: PlannedRouteStore
    @ObservedObject var locationService: SharedLocationService

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var selectedSection: RoutePlannerSection = .build
    @State private var cameraPosition = MapCameraPosition.userLocation(
        followsHeading: false,
        fallback: .automatic
    )
    @State private var waypoints: [CLLocationCoordinate2D] = []
    @State private var routeCoordinates: [CLLocationCoordinate2D] = []
    @State private var drawingCoordinates: [CLLocationCoordinate2D] = []
    @State private var routeDistanceMeters = 0.0
    @State private var routeName = "Мой маршрут"
    @State private var isDrawing = false
    @State private var isCalculating = false
    @State private var statusMessage = "Нажми «Рисовать» и проведи пальцем по нужному пути."
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if selectedSection == .build {
                    builder
                } else {
                    savedRoutes
                }
            }
            .navigationTitle(selectedSection == .build ? "" : "Маршруты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(selectedSection == .build ? .hidden : .visible, for: .navigationBar)
            .alert("Не удалось построить маршрут", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("Понятно", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var builder: some View {
        GeometryReader { _ in
            MapReader { proxy in
                ZStack {
                    Map(position: $cameraPosition) {
                        if let userCoordinate = locationService.coordinate {
                            Annotation("Моё местоположение", coordinate: userCoordinate, anchor: .center) {
                                UserLocationMapDot()
                            }
                        }

                        if routeCoordinates.count > 1 {
                            MapPolyline(coordinates: routeCoordinates)
                                .stroke(.black.opacity(0.55), lineWidth: 10)
                            MapPolyline(coordinates: routeCoordinates)
                                .stroke(.cyan, lineWidth: 5)
                        }

                        if drawingCoordinates.count > 1 {
                            MapPolyline(coordinates: drawingCoordinates)
                                .stroke(.orange, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [8, 6]))
                        }

                        if let first = routeCoordinates.first {
                            Annotation("Старт", coordinate: first, anchor: .center) {
                                RouteEndpointMapDot(label: "S", color: .green)
                            }
                        } else if let first = waypoints.first {
                            Annotation("Старт", coordinate: first, anchor: .center) {
                                RouteEndpointMapDot(label: "S", color: .green)
                            }
                        }

                        if routeCoordinates.count > 1, let last = routeCoordinates.last {
                            Annotation("Финиш", coordinate: last, anchor: .center) {
                                RouteEndpointMapDot(label: "F", color: .red)
                            }
                        } else if waypoints.count > 1, let last = waypoints.last {
                            Annotation("Финиш", coordinate: last, anchor: .center) {
                                RouteEndpointMapDot(label: "F", color: .red)
                            }
                        }

                        ForEach(RouteGeometry.kilometerMarkers(for: routeCoordinates)) { marker in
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
                    .ignoresSafeArea(edges: .top)
                    .onTapGesture { screenPoint in
                        guard !isDrawing,
                              let coordinate = proxy.convert(screenPoint, from: .local) else { return }
                        addMapPoint(coordinate)
                    }

                    if isDrawing {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                                    .onChanged { value in
                                        guard let coordinate = proxy.convert(value.location, from: .local) else { return }
                                        if let previous = drawingCoordinates.last {
                                            let distance = CLLocation(
                                                latitude: previous.latitude,
                                                longitude: previous.longitude
                                            ).distance(from: CLLocation(
                                                latitude: coordinate.latitude,
                                                longitude: coordinate.longitude
                                            ))
                                            guard distance >= 4 else { return }
                                        }
                                        drawingCoordinates.append(coordinate)
                                    }
                                    .onEnded { _ in
                                        let drawnLine = drawingCoordinates
                                        isDrawing = false
                                        guard drawnLine.count > 1 else {
                                            drawingCoordinates = []
                                            return
                                        }
                                        Task {
                                            await calculateRoute(from: drawnLine)
                                        }
                                    }
                            )
                    }

                    VStack(spacing: 0) {
                        topBar
                            .padding(.top, 8)

                        Spacer()

                        bottomPanel
                            .padding(.bottom, 8)
                    }
                    .padding(.horizontal, 14)
                }
                .background(Color(uiColor: .systemBackground))
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Picker("Раздел маршрутов", selection: $selectedSection) {
                ForEach(RoutePlannerSection.allCases, id: \.self) { section in
                    Text(section.rawValue).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))

            MapLayerPicker(isSatellite: $satelliteMapEnabled)
        }
    }

    private var bottomPanel: some View {
        VStack(spacing: 11) {
            HStack(alignment: .center) {
                Label(statusMessage, systemImage: isDrawing ? "pencil.tip.crop.circle" : "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.footnote.weight(.medium))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isCalculating {
                    ProgressView()
                }
            }

            if routeDistanceMeters > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Длина маршрута")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f км", routeDistanceMeters / 1_000))
                            .font(.title2.bold().monospacedDigit())
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("Отметки")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(RouteGeometry.kilometerMarkers(for: routeCoordinates).count) км")
                            .font(.title3.semibold().monospacedDigit())
                    }
                }
            }

            HStack(spacing: 9) {
                Button {
                    isDrawing.toggle()
                    drawingCoordinates = []
                    statusMessage = isDrawing
                        ? "Проведи пальцем по дорогам и тропам. Отпусти, чтобы проложить маршрут."
                        : "Перемещай карту или нажимай на неё, чтобы добавить точки."
                } label: {
                    Label(isDrawing ? "Рисуешь…" : "Рисовать", systemImage: "pencil.tip")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isDrawing ? .orange : .blue)
                .disabled(isCalculating)

                Button {
                    undoLastPoint()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 42)
                }
                .buttonStyle(.bordered)
                .disabled((waypoints.isEmpty && drawingCoordinates.isEmpty) || isCalculating)

                Button {
                    resetRoute()
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 42)
                }
                .buttonStyle(.bordered)
                .disabled((waypoints.isEmpty && routeCoordinates.isEmpty && drawingCoordinates.isEmpty) || isCalculating)
            }

            if routeDistanceMeters > 0 {
                HStack(spacing: 9) {
                    TextField("Название маршрута", text: $routeName)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.done)

                    Button {
                        store.add(
                            name: routeName,
                            distanceMeters: routeDistanceMeters,
                            coordinates: routeCoordinates
                        )
                        routeName = "Мой маршрут"
                        resetRoute()
                        selectedSection = .saved
                    } label: {
                        Label("Сохранить", systemImage: "bookmark.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(13)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    private var savedRoutes: some View {
        VStack(spacing: 0) {
            Picker("Раздел маршрутов", selection: $selectedSection) {
                ForEach(RoutePlannerSection.allCases, id: \.self) { section in
                    Text(section.rawValue).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            if store.routes.isEmpty {
                ContentUnavailableView(
                    "Сохранённых маршрутов пока нет",
                    systemImage: "map",
                    description: Text("Построй маршрут на карте и нажми «Сохранить»")
                )
            } else {
                List {
                    ForEach(store.routes) { route in
                        NavigationLink {
                            PlannedRouteDetailView(route: route, locationService: locationService)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(route.name)
                                    .font(.headline)
                                HStack {
                                    Text(String(format: "%.2f км", route.distanceKilometers))
                                    Text(route.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    Text("\(route.kilometerMarkers.count) отметок")
                                }
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDelete(perform: store.delete)
                }
                .listStyle(.plain)
            }
        }
    }

    private func addMapPoint(_ coordinate: CLLocationCoordinate2D) {
        waypoints.append(coordinate)
        routeCoordinates = []
        routeDistanceMeters = 0
        statusMessage = "Точек: \(waypoints.count). Добавь ещё или нажми «Рисовать»."
    }

    private func undoLastPoint() {
        if !drawingCoordinates.isEmpty {
            drawingCoordinates.removeLast()
        } else if !waypoints.isEmpty {
            waypoints.removeLast()
        } else {
            routeCoordinates = []
        }
        routeCoordinates = []
        routeDistanceMeters = 0
    }

    private func resetRoute() {
        waypoints = []
        routeCoordinates = []
        drawingCoordinates = []
        routeDistanceMeters = 0
        isDrawing = false
        statusMessage = "Нажми «Рисовать» и проведи пальцем по нужному пути."
    }

    @MainActor
    private func calculateRoute(from rawCoordinates: [CLLocationCoordinate2D]) async {
        guard rawCoordinates.count > 1 else { return }
        isCalculating = true
        routeCoordinates = []
        routeDistanceMeters = 0
        statusMessage = "Привязываю линию к пешеходным дорогам…"

        let simplified = RouteGeometry.simplify(rawCoordinates, toleranceMeters: 30)
        let routeWaypoints = RouteGeometry.cappedWaypoints(simplified, maximumCount: 7)

        await buildWalkingRoute(through: routeWaypoints)
    }

    @MainActor
    private func buildWalkingRoute(through routeWaypoints: [CLLocationCoordinate2D]) async {
        guard routeWaypoints.count > 1 else {
            isCalculating = false
            errorMessage = "Нарисуй маршрут подлиннее, чтобы можно было определить направление."
            return
        }

        var combinedCoordinates: [CLLocationCoordinate2D] = []

        do {
            for index in 0..<(routeWaypoints.count - 1) {
                let request = MKDirections.Request()
                request.source = MKMapItem(
                    placemark: MKPlacemark(coordinate: routeWaypoints[index])
                )
                request.destination = MKMapItem(
                    placemark: MKPlacemark(coordinate: routeWaypoints[index + 1])
                )
                request.transportType = .walking
                request.requestsAlternateRoutes = false

                let response = try await MKDirections(request: request).calculate()
                guard let route = response.routes.first else {
                    throw RoutePlanningError.noWalkingRoute
                }

                let polyline = route.polyline
                var segmentCoordinates = Array(
                    repeating: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                    count: polyline.pointCount
                )
                polyline.getCoordinates(
                    &segmentCoordinates,
                    range: NSRange(location: 0, length: polyline.pointCount)
                )

                if !combinedCoordinates.isEmpty, !segmentCoordinates.isEmpty {
                    segmentCoordinates.removeFirst()
                }
                combinedCoordinates.append(contentsOf: segmentCoordinates)
            }

            guard combinedCoordinates.count > 1 else {
                throw RoutePlanningError.noWalkingRoute
            }

            routeCoordinates = combinedCoordinates
            routeDistanceMeters = RouteGeometry.distance(of: combinedCoordinates)
            drawingCoordinates = []
            waypoints = [combinedCoordinates[0], combinedCoordinates[combinedCoordinates.count - 1]]
            let polyline = MKPolyline(
                coordinates: combinedCoordinates,
                count: combinedCoordinates.count
            )
            cameraPosition = .rect(polyline.boundingMapRect)
            statusMessage = "Маршрут построен. Километровые отметки добавлены автоматически."
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "Не удалось привязать весь рисунок к пешеходным дорогам."
        }

        isCalculating = false
    }
}

private enum RoutePlanningError: LocalizedError {
    case noWalkingRoute

    var errorDescription: String? {
        "Apple Maps не нашёл пешеходный путь для одного из участков. Попробуй нарисовать линию ближе к дороге или тропе либо сократить этот участок."
    }
}

private struct PlannedRouteDetailView: View {
    let route: PlannedRoute
    @ObservedObject var locationService: SharedLocationService

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var cameraPosition = MapCameraPosition.automatic

    private var coordinates: [CLLocationCoordinate2D] {
        route.coordinates.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Map(position: $cameraPosition) {
                    if let userCoordinate = locationService.coordinate {
                        Annotation("Моё местоположение", coordinate: userCoordinate, anchor: .center) {
                            UserLocationMapDot()
                        }
                    }

                    if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates)
                            .stroke(.black.opacity(0.55), lineWidth: 10)
                        MapPolyline(coordinates: coordinates)
                            .stroke(.cyan, lineWidth: 5)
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
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: 18))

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

                Text("Сохранён \(route.createdAt.formatted(date: .long, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let rect = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
            cameraPosition = .rect(rect)
        }
    }
}

private struct UserLocationMapDot: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.white)
                .frame(width: 24, height: 24)
            Circle()
                .fill(.blue)
                .frame(width: 16, height: 16)
            Circle()
                .stroke(.white.opacity(0.8), lineWidth: 1.5)
                .frame(width: 24, height: 24)
        }
        .shadow(color: .black.opacity(0.3), radius: 3)
    }
}

private struct RouteEndpointMapDot: View {
    let label: String
    let color: Color

    var body: some View {
        Text(label)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 3)
    }
}

private struct KilometerMapBadge: View {
    let kilometer: Int

    var body: some View {
        Text("\(kilometer) км")
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.black.opacity(0.78), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.85), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 3)
    }
}

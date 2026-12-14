import SwiftUI
import MapKit
import CoreLocation

private enum RoutePlannerSection: String, CaseIterable {
    case build = "Построить"
    case saved = "Сохранённые"
}

struct RoutePlannerView: View {
    @ObservedObject var store: PlannedRouteStore

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var selectedSection: RoutePlannerSection = .build
    @State private var cameraPosition = MapCameraPosition.userLocation(
        followsHeading: false,
        fallback: .automatic
    )
    @State private var startCoordinate: CLLocationCoordinate2D?
    @State private var finishCoordinate: CLLocationCoordinate2D?
    @State private var routeCoordinates: [CLLocationCoordinate2D] = []
    @State private var routeDistanceMeters = 0.0
    @State private var routeName = "Мой маршрут"
    @State private var isCalculating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Раздел маршрутов", selection: $selectedSection) {
                    ForEach(RoutePlannerSection.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if selectedSection == .build {
                    builder
                } else {
                    savedRoutes
                }
            }
            .padding(.top, 8)
            .navigationTitle("Маршруты")
            .navigationBarTitleDisplayMode(.inline)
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
        VStack(spacing: 14) {
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    UserAnnotation()

                    if routeCoordinates.count > 1 {
                        MapPolyline(coordinates: routeCoordinates)
                            .stroke(.blue, lineWidth: 6)
                    }

                    if let startCoordinate {
                        Marker("Старт", systemImage: "flag.fill", coordinate: startCoordinate)
                            .tint(.green)
                    }

                    if let finishCoordinate {
                        Marker("Финиш", systemImage: "flag.checkered", coordinate: finishCoordinate)
                            .tint(.red)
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
                .overlay(alignment: .bottom) {
                    Text(mapInstruction)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 12)
                }
                .onTapGesture { screenPoint in
                    guard let coordinate = proxy.convert(screenPoint, from: .local) else { return }
                    addMapPoint(coordinate)
                }
            }
            .frame(height: 350)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal)

            HStack(spacing: 12) {
                pointStatus(title: "Старт", isSelected: startCoordinate != nil, color: .green)
                pointStatus(title: "Финиш", isSelected: finishCoordinate != nil, color: .red)
            }
            .padding(.horizontal)

            if routeDistanceMeters > 0 {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Длина маршрута")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f км", routeDistanceMeters / 1_000))
                            .font(.title2.bold().monospacedDigit())
                    }
                    Spacer()
                    Label("Пеший маршрут", systemImage: "figure.walk")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal)
            }

            HStack(spacing: 10) {
                Button {
                    resetRoute()
                } label: {
                    Label("Сбросить", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(startCoordinate == nil && finishCoordinate == nil)

                Button {
                    Task { await calculateRoute() }
                } label: {
                    if isCalculating {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("Построить", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(startCoordinate == nil || finishCoordinate == nil || isCalculating)
            }
            .padding(.horizontal)

            if routeDistanceMeters > 0 {
                HStack(spacing: 10) {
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
                        selectedSection = .saved
                    } label: {
                        Label("Сохранить", systemImage: "bookmark.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal)
            }

            Spacer(minLength: 0)
        }
    }

    private var savedRoutes: some View {
        Group {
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
                            PlannedRouteDetailView(route: route)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(route.name)
                                    .font(.headline)
                                HStack {
                                    Text(String(format: "%.2f км", route.distanceKilometers))
                                    Text(route.createdAt.formatted(date: .abbreviated, time: .shortened))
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

    private var mapInstruction: String {
        if startCoordinate == nil {
            return "Нажми на карту, чтобы выбрать старт"
        }
        if finishCoordinate == nil {
            return "Теперь выбери точку финиша"
        }
        if routeCoordinates.isEmpty {
            return "Нажми «Построить», чтобы проложить путь"
        }
        return "Маршрут построен — его можно сохранить"
    }

    private func pointStatus(title: String, isSelected: Bool, color: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? color : .secondary)
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func addMapPoint(_ coordinate: CLLocationCoordinate2D) {
        routeCoordinates = []
        routeDistanceMeters = 0

        if startCoordinate == nil {
            startCoordinate = coordinate
        } else if finishCoordinate == nil {
            finishCoordinate = coordinate
        } else {
            startCoordinate = coordinate
            finishCoordinate = nil
        }
    }

    private func resetRoute() {
        startCoordinate = nil
        finishCoordinate = nil
        routeCoordinates = []
        routeDistanceMeters = 0
        isCalculating = false
    }

    @MainActor
    private func calculateRoute() async {
        guard let startCoordinate, let finishCoordinate else { return }

        isCalculating = true
        errorMessage = nil

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: startCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: finishCoordinate))
        request.transportType = .walking
        request.requestsAlternateRoutes = true

        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.min(by: { $0.expectedTravelTime < $1.expectedTravelTime }) else {
                errorMessage = "Для выбранных точек не удалось найти пешеходный маршрут."
                isCalculating = false
                return
            }

            let polyline = route.polyline
            var coordinates = Array(
                repeating: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                count: polyline.pointCount
            )
            polyline.getCoordinates(
                &coordinates,
                range: NSRange(location: 0, length: polyline.pointCount)
            )

            routeCoordinates = coordinates
            routeDistanceMeters = route.distance
            cameraPosition = .rect(polyline.boundingMapRect)
            isCalculating = false
        } catch {
            errorMessage = error.localizedDescription
            isCalculating = false
        }
    }
}

private struct PlannedRouteDetailView: View {
    let route: PlannedRoute

    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false

    private var coordinates: [CLLocationCoordinate2D] {
        route.coordinates.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Map {
                    if coordinates.count > 1 {
                        MapPolyline(coordinates: coordinates)
                            .stroke(.blue, lineWidth: 6)
                    }
                }
                .mapStyle(satelliteMapEnabled ? .imagery : .standard)
                .overlay(alignment: .topTrailing) {
                    MapLayerPicker(isSatellite: $satelliteMapEnabled)
                        .padding(12)
                }
                .frame(height: 360)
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
                        Text("Точек маршрута")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(route.coordinates.count)")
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
    }
}

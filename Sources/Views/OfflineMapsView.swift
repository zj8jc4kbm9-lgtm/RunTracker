import SwiftUI
import MapKit
import MapLibre

enum OfflineMapStyle {
    static let url = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    static func reachedLimit(_ pack: MLNOfflinePack) -> Bool {
        pack.progress.countOfTilesCompleted >= 2900 || pack.progress.countOfBytesCompleted >= 45_000_000
    }

    @MainActor static func enforceLimits() {
        for pack in MLNOfflineStorage.shared.packs ?? [] where pack.state == .active && reachedLimit(pack) {
            pack.suspend()
        }
    }

    static func configure() {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        config.httpAdditionalHeaders = ["User-Agent": "RunTracker/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "iOS") offline maps"]
        MLNNetworkConfiguration.sharedManager.sessionConfiguration = config
    }
}

struct OfflineMapsView: View {
    let route: PlannedRoute?

    init(route: PlannedRoute? = nil) {
        self.route = route
    }

    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var packs: [MLNOfflinePack] = []
    @State private var busy = false
    @State private var error: String?
    @State private var pendingDeletion: MLNOfflinePack?
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    private let storage = MLNOfflineStorage.shared

    var body: some View {
        List {
            Section("Скачать город или район") {
                HStack {
                    TextField("Название города или района", text: $query).submitLabel(.search).onSubmit { search() }
                    Button("Найти") { search() }.disabled(busy || query.isEmpty)
                }
                ForEach(Array(results.enumerated()), id: \.offset) { _, item in
                    Button { download(item) } label: {
                        VStack(alignment: .leading) {
                            Text(item.name ?? query)
                            Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(busy || packs.contains { $0.state == .active })
                }
                if busy { ProgressView() }
                Text("Одна загрузка за раз. Для больших городов лучше выбрать район. Спутник доступен онлайн.").font(.caption)
            }
            if let route {
                Section("Офлайн-карта маршрута") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(route.name).font(.headline)
                        Text(String(format: "%.2f км", route.distanceKilometers))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Скачается область примерно в 750 м по обе стороны маршрута. Это позволит открыть его без мобильного интернета.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let pack = routePack {
                            if pack.state == .complete {
                                Label("Карта маршрута доступна офлайн", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                let progress = pack.progress
                                ProgressView(
                                    value: Double(progress.countOfResourcesCompleted),
                                    total: max(1, Double(progress.countOfResourcesExpected), Double(progress.countOfResourcesCompleted))
                                )
                                Text(String(format: "%.1f МБ · %llu тайлов", Double(progress.countOfBytesCompleted) / 1_000_000, progress.countOfTilesCompleted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            download(route)
                        } label: {
                            Label(
                                routePack?.state == .active ? "Загрузка карты…" :
                                    (routePack?.state == .complete ? "Карта загружена" :
                                        (routePack == nil ? "Скачать карту вдоль маршрута" : "Продолжить загрузку")),
                                systemImage: routePack?.state == .complete ? "checkmark.circle" : "arrow.down.circle"
                            )
                        }
                        .disabled(busy || hasActiveDownload || routePack?.state == .complete || routePack.map(reachedLimit) == true)
                    }
                }
            }

            Section("Загруженные карты") {
                if packs.isEmpty { Text("Нет карт").foregroundStyle(.secondary) }
                ForEach(Array(packs.enumerated()), id: \.offset) { _, pack in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(data: pack.context, encoding: .utf8) ?? "Карта").font(.headline)
                        let p = pack.progress
                        Text(String(format: "%.1f МБ · %llu тайлов", Double(p.countOfBytesCompleted) / 1_000_000, p.countOfTilesCompleted)).font(.caption)
                        if pack.state == .complete { Label("Доступна офлайн", systemImage: "checkmark.circle").foregroundStyle(.green) }
                        else {
                            ProgressView(value: Double(p.countOfResourcesCompleted), total: max(1, Double(p.countOfResourcesExpected), Double(p.countOfResourcesCompleted)))
                            if reachedLimit(pack) {
                                Text("Достигнут лимит. Выбери меньший район.").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button(pack.state == .active ? "Пауза" : "Продолжить") {
                                    if pack.state == .active { pack.suspend() }
                                    else if pack.state == .inactive, !hasActiveDownload { pack.resume() }
                                }
                                .buttonStyle(.borderless)
                                .disabled(busy || pack.state == .unknown || (pack.state != .active && hasActiveDownload))
                            }
                        }
                        HStack {
                            Button("Обновить") {
                                guard !busy, !hasActiveDownload, pack.state == .complete else { return }
                                busy = true
                                storage.invalidatePack(pack) { issue in
                                    DispatchQueue.main.async {
                                        busy = false
                                        if let issue { error = "Не удалось обновить карту. " + issue.localizedDescription }
                                        else if pack.state != .invalid, !hasActiveDownload { pack.resume() }
                                        refresh()
                                    }
                                }
                            }.buttonStyle(.borderless)
                            .disabled(busy || hasActiveDownload || pack.state != .complete)
                            Spacer()
                            Button("Удалить", role: .destructive) { pendingDeletion = pack }
                                .buttonStyle(.borderless).disabled(busy)
                        }
                    }
                }
            }
            Section { Text("© OpenStreetMap contributors · OpenFreeMap").font(.caption) }
        }
        .navigationTitle("Офлайн-карты")
        .onAppear { refresh() }
        .onChange(of: query) { _, _ in results = [] }
        .onReceive(timer) { _ in
            OfflineMapStyle.enforceLimits()
            refresh()
        }
        .confirmationDialog("Удалить скачанную карту?", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible, presenting: pendingDeletion) { pack in
            Button("Удалить", role: .destructive) {
                guard !busy, pack.state != .invalid else { return }
                busy = true
                if pack.state == .active { pack.suspend() }
                packs.removeAll { $0 === pack }
                storage.removePack(pack) { issue in
                    DispatchQueue.main.async {
                        busy = false
                        if let issue { error = "Не удалось удалить карту. " + issue.localizedDescription }
                        refresh()
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
        }
        .alert("Офлайн-карты", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var routePack: MLNOfflinePack? {
        guard let route else { return nil }
        let prefix = "route:\(route.id.uuidString)|"
        return packs.first {
            (String(data: $0.context, encoding: .utf8) ?? "").hasPrefix(prefix)
        }
    }

    private var hasActiveDownload: Bool {
        (storage.packs ?? []).contains { $0.state == .active }
    }

    private func reachedLimit(_ pack: MLNOfflinePack) -> Bool {
        OfflineMapStyle.reachedLimit(pack)
    }

    private func refresh() {
        packs = (storage.packs ?? []).filter { $0.state != .invalid }
        for pack in packs where pack.state == .unknown { pack.requestProgress() }
    }

    private func download(_ route: PlannedRoute) {
        guard !busy, !hasActiveDownload else { return }
        refresh()

        if let existing = routePack {
            guard existing.state != .complete, !reachedLimit(existing) else { return }
            existing.resume()
            refresh()
            return
        }

        let coordinates = route.coordinates.map(\.coordinate)
        guard coordinates.count >= 2 else {
            error = "В сохранённом маршруте недостаточно точек для загрузки карты."
            return
        }

        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let midLatitude = ((latitudes.min() ?? 0) + (latitudes.max() ?? 0)) / 2
        let latitudePadding = 750.0 / 111_000.0
        let longitudePadding = 750.0 / (111_000.0 * max(0.15, cos(midLatitude * .pi / 180)))

        let southWest = CLLocationCoordinate2D(
            latitude: max(-85, (latitudes.min() ?? 0) - latitudePadding),
            longitude: max(-180, (longitudes.min() ?? 0) - longitudePadding)
        )
        let northEast = CLLocationCoordinate2D(
            latitude: min(85, (latitudes.max() ?? 0) + latitudePadding),
            longitude: min(180, (longitudes.max() ?? 0) + longitudePadding)
        )

        let bounds = MLNCoordinateBounds(sw: southWest, ne: northEast)
        let region = MLNTilePyramidOfflineRegion(
            styleURL: OfflineMapStyle.url,
            bounds: bounds,
            fromZoomLevel: 10,
            toZoomLevel: 15
        )
        let context = Data("route:\(route.id.uuidString)|\(route.name)".utf8)

        busy = true
        storage.addPack(for: region, withContext: context) { pack, err in
            DispatchQueue.main.async {
                busy = false
                if let err {
                    error = "Не удалось скачать карту маршрута: \(err.localizedDescription)"
                } else {
                    pack?.resume()
                    refresh()
                }
            }
        }
    }

    private func search() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !term.isEmpty else { return }
        results = []
        busy = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = term
        request.resultTypes = .address
        Task { @MainActor in
            defer { busy = false }
            do {
                let found = try await MKLocalSearch(request: request).start().mapItems
                guard query.trimmingCharacters(in: .whitespacesAndNewlines) == term else { return }
                results = found
            } catch {
                if query.trimmingCharacters(in: .whitespacesAndNewlines) == term {
                    self.error = "Не удалось найти населённый пункт. Проверь интернет."
                }
            }
        }
    }

    private func download(_ item: MKMapItem) {
        guard !busy, !hasActiveDownload else { return }
        let center = item.placemark.coordinate
        // CLPlacemark's region is a geocoding estimate, not an administrative boundary.
        let radius = min(15000, max(3000, (item.placemark.region as? CLCircularRegion)?.radius ?? 7000))
        let area = MKCoordinateRegion(center: center, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
        let sw = CLLocationCoordinate2D(latitude: center.latitude - area.span.latitudeDelta / 2, longitude: center.longitude - area.span.longitudeDelta / 2)
        let ne = CLLocationCoordinate2D(latitude: center.latitude + area.span.latitudeDelta / 2, longitude: center.longitude + area.span.longitudeDelta / 2)
        let bounds = MLNCoordinateBounds(sw: sw, ne: ne)
        let region = MLNTilePyramidOfflineRegion(styleURL: OfflineMapStyle.url, bounds: bounds, fromZoomLevel: 10, toZoomLevel: 15)
        busy = true
        storage.addPack(for: region, withContext: Data((item.name ?? query).utf8)) { pack, err in
            DispatchQueue.main.async {
                busy = false
                if let err { error = err.localizedDescription }
                else { pack?.resume(); refresh() }
            }
        }
    }
}

final class RunViewport {
    var region: MKCoordinateRegion?

    @MainActor static func downloadedAreas() -> [DownloadedArea] {
        (MLNOfflineStorage.shared.packs ?? []).compactMap { pack -> DownloadedArea? in
            if pack.state == .unknown { pack.requestProgress() }
            guard pack.state == .complete,
                  let region = pack.region as? MLNTilePyramidOfflineRegion else { return nil }
            let bounds = region.bounds
            return DownloadedArea(south: bounds.sw.latitude, west: bounds.sw.longitude,
                                  north: bounds.ne.latitude, east: bounds.ne.longitude)
        }
    }
}

struct OfflineRunMap: UIViewRepresentable {
    let viewport: RunViewport
    let width: Double
    let centerRequest: Int
    var lines: [[CLLocationCoordinate2D]]
    var planned: [CLLocationCoordinate2D]
    var location: CLLocationCoordinate2D?
    var height: Double = 260

    func makeCoordinator() -> Coordinator { Coordinator(viewport) }
    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: OfflineMapStyle.url)
        context.coordinator.centerRequest = centerRequest
        map.delegate = context.coordinator
        if let region = viewport.region {
            let vertical = region.span.latitudeDelta / max(0.08, cos(region.center.latitude * .pi / 180))
            let span = max(0.001, region.span.longitudeDelta, vertical * width / height)
            let zoom = min(15, max(10, log2(360 * max(1, width) / (512 * span))))
            map.setCenter(region.center, zoomLevel: zoom, animated: false)
            context.coordinator.centered = true
        } else if let location {
            map.setCenter(location, zoomLevel: 14, animated: false)
        }
        return map
    }
    func updateUIView(_ map: MLNMapView, context: Context) {
        let c = context.coordinator
        if c.centerRequest != centerRequest {
            c.centerRequest = centerRequest
            c.centered = false
        }
        if !c.centered, let location { map.setCenter(location, zoomLevel: 14, animated: false); c.centered = true }
        if let annotations = map.annotations { map.removeAnnotations(annotations) }
        if planned.count > 1 {
            let line = MLNPolyline(coordinates: planned, count: UInt(planned.count))
            line.title = "planned"
            map.addAnnotation(line)
        }
        for coordinates in lines where coordinates.count > 1 {
            let line = MLNPolyline(coordinates: coordinates, count: UInt(coordinates.count))
            map.addAnnotation(line)
        }
        if let location {
            let marker = MLNPointAnnotation()
            marker.coordinate = location
            map.addAnnotation(marker)
        }
    }
    final class Coordinator: NSObject, MLNMapViewDelegate {
        let viewport: RunViewport
        init(_ viewport: RunViewport) { self.viewport = viewport; super.init() }
        var centerRequest = 0
        var centered = false
        func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
            guard centered, mapView.bounds.width > 0 else { return }
            let bounds = mapView.visibleCoordinateBounds
            let lat = bounds.ne.latitude - bounds.sw.latitude
            let lon = bounds.ne.longitude - bounds.sw.longitude
            guard lat > 0, lat < 170, lon > 0, lon < 360 else { return }
            viewport.region = MKCoordinateRegion(center: mapView.centerCoordinate,
                                                 span: MKCoordinateSpan(latitudeDelta: lat, longitudeDelta: lon))
        }
        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            annotation.title == "planned" ? .gray : UIColor(red: 0.55, green: 0.78, blue: 0.1, alpha: 1)
        }
        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat { 5 }
    }
}

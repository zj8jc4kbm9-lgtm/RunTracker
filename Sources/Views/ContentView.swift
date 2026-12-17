import SwiftUI
import MapKit
import Charts
import Pow

struct ContentView: View {
    @StateObject private var tracker = LocationTrackingManager.shared
    @StateObject private var store = RunStore()
    @StateObject private var routeStore = PlannedRouteStore()
    @StateObject private var locationService = SharedLocationService()
    @StateObject private var networkMonitor = NetworkMonitor()
    @AppStorage("offlineRunMap") private var legacyOfflineRunMap = false
    @AppStorage("runMapMode") private var runMapMode = "automatic"
    @State private var showOfflineMaps = false
    @State private var showLaunchSplash = true
    @AppStorage("selectedRunningShoe") private var shoeID = ""
    @AppStorage("runningShoes") private var shoeData = Data()
    private var shoes: [RunningShoe] {
        RunningShoe.collection(RunningShoe.decode(shoeData), runs: store.runs)
    }
    private var selectedShoe: RunningShoe? { shoes.first { $0.id.uuidString == shoeID } }
    @State private var selectedTab = 0
    @State private var selectedRouteID: UUID?
    @State private var period = 0
    @State private var recordsExpanded = false
    @State private var finishCount = 0
    @State private var completedRun: RunRecord?
    @State private var confirmFinish = false
    @AppStorage("targetPaceSeconds") private var targetPace = 0
    @State private var showPaceSettings = false
    @State private var showTrainingTools = false
    @AppStorage("hideRunMap") private var hideRunMap = false
    @State private var revealMap = false
    @State private var intervalPlan = IntervalPlan.load()
    @State private var coachWorkout: CoachWorkout?
    @StateObject private var heartMonitor = HeartRateMonitor()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $selectedTab) {
            runScreen
                .tabItem {
                    Label("Тренировка", systemImage: "figure.run")
                }
                .tag(0)

            RoutePlannerView(store: routeStore, locationService: locationService)
                .tabItem {
                    Label("Маршруты", systemImage: "map")
                }
                .tag(1)

            historyScreen
                .tabItem {
                    Label("История", systemImage: "clock")
                }
                .tag(2)

            statisticsScreen
                .tabItem {
                    Label("Статистика", systemImage: "chart.bar")
                }
                .tag(3)

            CoachView(runs: store.runs, tracking: tracker.isTracking, connected: networkMonitor.isConnected) { workout in
                coachWorkout = workout
                selectedTab = 0
            }
            .tabItem { Label("Тренер", systemImage: "sparkles") }
            .tag(4)
        }
        .tint(Color.primary)
        .sensoryFeedback(.selection, trigger: selectedTab)
        .allowsHitTesting(!showLaunchSplash)
        .accessibilityHidden(showLaunchSplash)
        .overlay {
            if showLaunchSplash {
                LaunchSplashView {
                    showLaunchSplash = false
                }
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .onAppear {
            if UserDefaults.standard.object(forKey: "runMapMode") == nil {
                runMapMode = legacyOfflineRunMap ? "offline" : "automatic"
            }
            tracker.reconcileHistory(store.runs)
            updatePreview()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { tracker.saveCheckpoint() }
            updatePreview()
        }
        .onChange(of: selectedTab) { _, _ in updatePreview() }
        .onChange(of: tracker.isTracking) { _, _ in updatePreview() }
        .onChange(of: tracker.isPaused) { _, _ in updatePreview() }
        .sheet(item: $completedRun) { run in
            RunFinishPresentation(run: run, history: store.runs) { completedRun = nil; selectedTab = 2 }
        }
        .onReceive(clock) { _ in
            tracker.refreshElapsed()
            heartMonitor.expire()
            if !showOfflineMaps { OfflineMapStyle.enforceLimits() }
        }
        .alert("Сообщение", isPresented: Binding(
            get: { tracker.errorMessage != nil || locationService.errorMessage != nil || store.errorMessage != nil },
            set: {
                if !$0 {
                    tracker.errorMessage = nil
                    locationService.errorMessage = nil
                    store.errorMessage = nil
                }
            }
        )) {
            Button("Понятно", role: .cancel) {
                tracker.errorMessage = nil
                locationService.errorMessage = nil
                    store.errorMessage = nil
            }
        } message: {
            Text(tracker.errorMessage ?? locationService.errorMessage ?? store.errorMessage ?? "")
        }
    }

    private func updatePreview() {
        let visible = selectedTab == 1 || selectedTab == 2 ||
            (selectedTab == 0 && (!tracker.isTracking || tracker.isPaused))
        if scenePhase == .active && visible { locationService.start() }
        else { locationService.stop() }
    }

    private var paceCoach: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Целевой темп", systemImage: "speedometer").font(.subheadline.weight(.semibold))
                Spacer()
                Button(targetPace > 0 ? Self.paceString(Double(targetPace)) + " /км" : "Настроить") { showPaceSettings = true }
                    .font(.subheadline.weight(.semibold))
            }
            if targetPace > 0, tracker.isTracking, !tracker.isPaused, let pace = tracker.currentPaceSecondsPerKilometer() {
                let delta = Int(pace.rounded()) - targetPace
                let close = abs(delta) <= 10
                HStack {
                    Image(systemName: close ? "checkmark.circle.fill" : (delta > 0 ? "arrow.up.circle" : "arrow.down.circle"))
                    Text(close ? "В целевом темпе" : (delta > 0 ? "Медленнее цели на \(delta) с/км" : "Быстрее цели на \(-delta) с/км"))
                }.font(.caption.weight(.medium)).foregroundStyle(.primary)
                GeometryReader { geo in
                    let position = min(1.0, max(0.0, 0.5 + Double(delta) / 120))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.secondary.opacity(0.15))
                        Capsule().fill(Color.runAccent).frame(width: geo.size.width * 0.16).offset(x: geo.size.width * 0.42)
                        Circle().fill(.primary).frame(width: 10, height: 10).offset(x: (geo.size.width - 10) * position)
                    }
                }.frame(height: 10).animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: delta)
            }
        }.padding(14).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }

    private var paceSettings: some View {
        NavigationStack {
            Form {
                Picker("Целевой темп", selection: $targetPace) {
                    Text("Выключен").tag(0)
                    ForEach(Array(stride(from: 180, through: 720, by: 15)), id: \.self) { seconds in
                        Text(Self.paceString(Double(seconds)) + " мин/км").tag(seconds)
                    }
                }
            }.navigationTitle("Темп").toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { showPaceSettings = false } }
            }
        }.presentationDetents([.medium])
    }

    private var selectedRoute: PlannedRoute? {
        routeStore.routes.first { $0.id == selectedRouteID }
    }


    private var selectedTarget: Double? {
        coachWorkout.map { $0.kilometers * 1000 } ?? selectedRoute?.distanceMeters
    }

    private var displayedPlan: Binding<IntervalPlan> {
        if tracker.isTracking { return .constant(tracker.activePlan) }
        return Binding(get: { coachWorkout?.intervals ?? intervalPlan }, set: { updated in
            if coachWorkout != nil { coachWorkout?.intervals = updated }
            else { intervalPlan = updated; updated.save() }
        })
    }

    @ViewBuilder private var runControls: some View {
        if tracker.isFinishing {
            ProgressView("Сохраняем дистанцию…")
        } else if tracker.isTracking {
            let controls = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            controls {
                if tracker.isPaused {
                    Button {
                        tracker.resume()
                    } label: {
                        Label("Продолжить", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .modifier(RunGlassButton(prominent: true))
                    .tint(.runAccent)
                    .foregroundStyle(.black)
                } else {
                    Button {
                        tracker.pause()
                    } label: {
                        Label("Пауза", systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .modifier(RunGlassButton())
                }

                Button(role: .destructive) {
                    confirmFinish = true
                } label: {
                    Label("Завершить", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .modifier(RunGlassButton(prominent: true))
                .tint(.red)
            }
        } else {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.75)) {
                    showTrainingTools = false
                    tracker.start(targetDistance: selectedTarget, path: selectedRoute?.coordinates ?? [], workout: coachWorkout)
                }
            } label: {
                Label("Начать тренировку", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
            }
            .modifier(RunGlassButton(prominent: true))
            .tint(.runAccent)
            .foregroundStyle(.black)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private var runScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    RunDashboard(tracker: tracker, target: tracker.isTracking ? tracker.targetDistance : selectedTarget)
                    GPSStatus(tracker: tracker, preview: locationService)
                    if let target = tracker.isTracking ? tracker.targetDistance : selectedTarget {
                        let remaining = max(0, target - tracker.distanceMeters)
                        HStack(spacing: 10) {
                            metric(title: "Осталось", value: String(format: "%.2f", remaining / 1000), unit: "км")
                            metric(title: "Прогноз финиша", value: tracker.distanceMeters > 50 ? Self.timeString(tracker.elapsedSeconds + remaining * tracker.elapsedSeconds / tracker.distanceMeters) : "—", unit: "общее время")
                        }
                    }
                    if let workout = tracker.isTracking ? tracker.coachWorkout : coachWorkout {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(workout.title, systemImage: "sparkles").font(.headline)
                                Spacer()
                                if !tracker.isTracking { Button { coachWorkout = nil } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Убрать тренировку") }
                            }
                            Text(String(format: "Цель: %.1f км", workout.kilometers)).font(.title2.bold().monospacedDigit())
                            ProgressView(value: min(1, tracker.isTracking ? tracker.distanceMeters / max(1, workout.kilometers * 1000) : 0)).tint(.runAccent)
                            Text(workout.explanation).font(.caption).foregroundStyle(.secondary)
                        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                    }
                    HeartRatePanel(monitor: heartMonitor)
                    DisclosureGroup(isExpanded: $showTrainingTools) {
                        VStack(alignment: .leading, spacing: 14) {
                            NavigationLink {
                                RunPreferences(tracker: tracker)
                            } label: {
                                Label("Параметры бега", systemImage: "slider.horizontal.3")
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            paceCoach
                            IntervalCoach(plan: displayedPlan, elapsed: tracker.elapsedSeconds, tracking: tracker.isTracking)
                        }
                        .padding(.top, 10)
                    } label: {
                        Label {
                            Text("Инструменты тренировки").font(.subheadline.weight(.semibold))
                        } icon: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                    .padding(14)
                    .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                    if !tracker.isTracking {
                        NavigationLink {
                            ShoeCollection(store: store)
                        } label: {
                            HStack {
                                ShoePhoto(id: selectedShoe?.id)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Мои кроссовки").font(.caption).foregroundStyle(.secondary)
                                    Text(selectedShoe?.name ?? (shoes.isEmpty ? "Добавить пару" : "Без пары"))
                                        .font(.subheadline.weight(.semibold))
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }.padding(12)
                                .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
                        }
                        Picker("Маршрут", selection: $selectedRouteID) {
                            Text("Без маршрута").tag(UUID?.none)
                            ForEach(routeStore.routes) { route in
                                Text(route.name).tag(Optional(route.id))
                            }
                        }.pickerStyle(.menu)
                    }
                    if hideRunMap && tracker.isTracking {
                        Button {
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { revealMap.toggle() }
                        } label: {
                            Label(revealMap ? "Скрыть карту" : "Показать карту", systemImage: "map")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }
                    if !hideRunMap || !tracker.isTracking || revealMap {
                        RunMapPanel(tracker: tracker, locationService: locationService,
                                networkMonitor: networkMonitor, selectedRoute: selectedRoute,
                                showOfflineMaps: $showOfflineMaps)
                    }
                    if tracker.isRecoveredSession {
                        Label(
                            "Найдена незавершённая тренировка. Запись восстановлена и поставлена на паузу.",
                            systemImage: "arrow.uturn.backward.circle"
                        )
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }


                }
                .padding()
            }
            .id(finishCount)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                runControls
                    .font(.headline)
                    .minimumScaleFactor(0.75)
                    .controlSize(tracker.isTracking ? .regular : .large)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: tracker.isTracking)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: tracker.isPaused)
            }
            .confirmationDialog("Завершить тренировку?", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Сохранить и завершить", role: .destructive) {
                    Task { @MainActor in
                        if let run = await tracker.finish(shoe: selectedShoe, save: { store.add($0) }) {
                            coachWorkout = nil
                            selectedRouteID = nil
                            revealMap = false
                            showTrainingTools = false
                            finishCount += 1
                            completedRun = run
                        }
                    }
                }
                Button("Продолжить запись", role: .cancel) {}
            }
            .sheet(isPresented: $showPaceSettings) { paceSettings }
            .navigationTitle("Тренировка")
            .onChange(of: hideRunMap) { _, _ in revealMap = false }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        RunSettingsView(store: store, tracker: tracker)
                    } label: { Label("Настройки", systemImage: "gearshape") }
                }
            }
            .sheet(isPresented: $showOfflineMaps) { NavigationStack { OfflineMapsView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Готово") { showOfflineMaps = false } } } } }
        }
    }

    private var historyScreen: some View {
        NavigationStack {
            Group {
                if store.runs.isEmpty {
                    ContentUnavailableView(
                        "Пробежек пока нет",
                        systemImage: "figure.run",
                        description: Text("Завершённые тренировки появятся здесь")
                    )
                } else {
                    List {
                        ForEach(store.runs) { run in
                            NavigationLink {
                                RunDetailView(run: run, store: store, locationService: locationService)
                            } label: {
                                HStack(spacing: 12) {
                                    if !dynamicTypeSize.isAccessibilitySize {
                                        RouteThumbnail(sections: run.points.recordedLines)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(String(format: "%.2f км", run.distanceKilometers))
                                            .font(.title3.bold().monospacedDigit())
                                        Text("\(Self.timeString(run.duration))  ·  \(Self.paceString(run.averagePaceSecondsPerKilometer)) /км")
                                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .onDelete(perform: store.delete)
                    }
                }
            }
            .navigationTitle("История")
            .changeEffect(.feedback(hapticNotification: .success), value: finishCount)
            .changeEffect(.spray(origin: .top) { Image(systemName: "sparkle").foregroundStyle(Color.runAccent) }, value: finishCount, isEnabled: !reduceMotion)
        }
    }

    private var filteredRuns: [RunRecord] {
        let calendar = Calendar.current
        let now = Date()
        let component: Calendar.Component = period == 0 ? .weekOfYear : period == 1 ? .month : .year
        guard period < 3, let interval = calendar.dateInterval(of: component, for: now) else { return store.runs }
        return store.runs.filter { $0.startedAt >= interval.start && $0.startedAt < interval.end && $0.startedAt <= now }
    }

    private var statisticsScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    TrainingInsights(runs: store.runs)
                    if !store.runs.isEmpty { RunWorld(runs: store.runs) }
                    if !store.runs.isEmpty { MedalCollection(runs: store.runs) }
                    Picker("Период", selection: $period) {
                        Text("Неделя").tag(0)
                        Text("Месяц").tag(1)
                        Text("Год").tag(2)
                        Text("Всё").tag(3)
                    }.pickerStyle(.segmented)
                    Chart {
                        ForEach(filteredRuns) { run in
                            BarMark(x: .value("Дата", run.startedAt, unit: .day), y: .value("Км", run.distanceKilometers))
                                .foregroundStyle(Color.runPanel.opacity(0.84))
                        }
                    }.frame(height: 160)
                    .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8), value: period)
                    .chartYAxisLabel("км")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 10),
                                             count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                        statisticsMetric(
                            title: "Всего пробежек",
                            value: "\(filteredRuns.count)",
                            unit: ""
                        )
                        statisticsMetric(
                            title: "Общий километраж",
                            value: String(format: "%.1f", filteredRuns.reduce(0) { $0 + $1.distanceKilometers }),
                            unit: "км"
                        )
                        statisticsMetric(
                            title: "Самая длинная",
                            value: String(format: "%.2f", filteredRuns.map(\.distanceKilometers).max() ?? 0),
                            unit: "км"
                        )
                        statisticsMetric(
                            title: "Общее время",
                            value: Self.timeString(filteredRuns.reduce(0) { $0 + $1.duration }),
                            unit: ""
                        )
                    }

                    DisclosureGroup("Личные рекорды", isExpanded: $recordsExpanded) {
                        VStack(alignment: .leading, spacing: 12) {

                        ForEach(Array(bestDistances.enumerated()), id: \.offset) { entry in
                            let item = entry.element
                            let best = store.runs
                                .compactMap { $0.fastestTime(forDistanceMeters: item.meters) }
                                .min()

                            HStack {
                                Text(item.title)
                                Spacer()
                                Text(best.map(Self.timeString) ?? "—")
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                            Divider()
                        }

                        Text("Рекорды рассчитываются по GPS-точкам и появятся после записи соответствующих дистанций.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                        }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .navigationTitle("Статистика")

        }
    }

    private var bestDistances: [(title: String, meters: Double)] {
        [
            ("1 км", 1_000),
            ("5 км", 5_000),
            ("10 км", 10_000),
            ("Полумарафон", 21_097.5),
            ("Марафон", 42_195),
            ("60 км", 60_000)
        ]
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var statTitleHeight: CGFloat = 40
    @ScaledMetric(relativeTo: .caption) private var statUnitHeight: CGFloat = 18

    private func statisticsMetric(title: String, value: String, unit: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(height: statTitleHeight)
            Text(value)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(height: 36)
            Text(unit.isEmpty ? " " : unit)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: statUnitHeight)
                .accessibilityHidden(unit.isEmpty)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 62 + statTitleHeight + statUnitHeight)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private func metric(title: String, value: String, unit: String) -> some View {
        VStack(spacing: 5) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: value)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if !unit.isEmpty {
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    static func timeString(_ seconds: TimeInterval) -> String {
        guard let total = Int(exactly: seconds.rounded(.towardZero)), total >= 0 else { return "--:--" }
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%02d:%02d", minutes, remainder)
    }

    static func paceString(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "--:--" }
        guard let total = Int(exactly: seconds.rounded()) else { return "--:--" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct RunDetailView: View {
    let run: RunRecord
    @ObservedObject var store: RunStore
    @AppStorage("runningShoes") private var shoeData = Data()
    @ObservedObject var locationService: SharedLocationService
    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var shareURL: URL?
    @State private var exportError: String?


    private var coordinates: [CLLocationCoordinate2D] {
        run.points.map(\.coordinate)
    }

    var body: some View {
        let splits = run.kilometerSplits
        ScrollView {
            VStack(spacing: 18) {
                Map(position: $cameraPosition) {
                    if let userCoordinate = locationService.coordinate {
                        Annotation("", coordinate: userCoordinate, anchor: .center) {
                            UserLocationMapDot()
                        }
                    }

                    ForEach(run.estimatedPaths ?? []) { estimate in
                        MapPolyline(coordinates: estimate.path.map(\.coordinate))
                            .stroke(.orange, style: StrokeStyle(lineWidth: 4, dash: [6, 5]))
                    }
                    let lines = run.points.recordedLines
                    ForEach(lines.indices, id: \.self) { index in
                        MapPolyline(coordinates: lines[index])
                            .stroke(.black.opacity(0.55), lineWidth: 10)
                        MapPolyline(coordinates: lines[index])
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

                    ForEach(run.kilometerMarkers) { marker in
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
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topTrailing) {
                    MapLayerPicker(isSatellite: $satelliteMapEnabled)
                        .padding(10)
                }

                if run.estimatedPaths?.isEmpty == false {
                    Label("Оранжевый пунктир — вероятный путь по выбранному маршруту", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    detailMetric("Расстояние", String(format: "%.2f км", run.distanceKilometers))
                    detailMetric("Время", ContentView.timeString(run.duration))
                }
                HStack {
                    detailMetric("Средний темп", "\(ContentView.paceString(run.averagePaceSecondsPerKilometer)) мин/км")
                }
                ShoeMenu(shoes: RunningShoe.collection(RunningShoe.decode(shoeData), runs: store.runs),
                         selected: store.runs.first(where: { $0.id == run.id })?.shoe) {
                    store.assign($0, to: run.id)
                }
                RunStoryView(run: run, history: store.runs)

                if !splits.isEmpty {
                    Text("Темп по километрам").font(.headline)
                    Chart(splits) { split in
                        BarMark(x: .value("Км", split.kilometer), y: .value("Мин/км", split.seconds / 60))
                            .foregroundStyle(Color.runAccent)
                    }.frame(height: 160)
                }

                if run.points.contains(where: { $0.elapsedSeconds != nil }) {
                    Text("Высота").font(.headline)
                    Chart {
                        ForEach(run.points) { point in
                            if let elapsed = point.elapsedSeconds {
                                LineMark(x: .value("Минуты", elapsed / 60), y: .value("Метры", point.altitude))
                                    .foregroundStyle(.black)
                            }
                        }
                    }.frame(height: 160)
                }

                if !splits.isEmpty {
                    DisclosureGroup("Отрезки по километрам") {
                        ForEach(splits) { split in
                            HStack {
                                Text("\(split.kilometer) км")
                                Spacer()
                                Text("\(ContentView.paceString(split.seconds)) мин/км")
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                            Divider()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }

                Text(run.startedAt.formatted(date: .long, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("Тренировка")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if coordinates.count > 1 {
                let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
                cameraPosition = .rect(polyline.boundingMapRect)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    do {
                        shareURL = try GPXExporter.export(run)
                    } catch {
                        exportError = error.localizedDescription
                    }
                } label: {
                    Text("GPX").font(.caption.bold())
                }
                .accessibilityLabel("Экспортировать маршрут GPX")
            }
        }
        .sheet(
            isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )
        ) {
            if let shareURL {
                ActivityShareSheet(activityItems: [shareURL])
                    .ignoresSafeArea()
            }
        }
        .alert(
            "Не удалось экспортировать GPX",
            isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )
        ) {
            Button("Понятно", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private func detailMetric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

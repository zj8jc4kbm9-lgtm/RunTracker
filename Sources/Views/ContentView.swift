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
    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @AppStorage("offlineRunMap") private var legacyOfflineRunMap = false
    @AppStorage("runMapMode") private var runMapMode = "automatic"
    @State private var showOfflineMaps = false
    @State private var showLaunchSplash = true
    @State private var runMapPosition = MapCameraPosition.userLocation(
        followsHeading: false,
        fallback: .automatic
    )
    @AppStorage("kilometerVoiceEnabled") private var kilometerVoiceEnabled = true
    @AppStorage("waterReminderEnabled") private var waterReminderEnabled = false
    @AppStorage("waterReminderMinutes") private var waterReminderMinutes = 20
    @AppStorage("foodReminderEnabled") private var foodReminderEnabled = false
    @AppStorage("foodReminderMinutes") private var foodReminderMinutes = 40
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
    @State private var intervalPlan = IntervalPlan.load()
    @State private var coachWorkout: CoachWorkout?
    @StateObject private var heartMonitor = HeartRateMonitor()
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
                intervalPlan = workout.intervals
                intervalPlan.save()
                targetPace = 0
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
            locationService.start()
        }
        .sheet(item: $completedRun) { run in
            RunFinishPresentation(run: run) { completedRun = nil; selectedTab = 2 }
        }
        .onReceive(clock) { _ in
            tracker.refreshElapsed()
            heartMonitor.expire()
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

    private var isOfflineMapActive: Bool {
        switch runMapMode {
        case "offline": return true
        case "online": return false
        default: return !networkMonitor.isConnected
        }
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

    private var runScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let workout = coachWorkout {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(workout.title, systemImage: "sparkles").font(.headline)
                                Spacer()
                                if !tracker.isTracking { Button { coachWorkout = nil; intervalPlan.enabled = false; intervalPlan.save() } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Убрать тренировку") }
                            }
                            Text(String(format: "Цель: %.1f км", workout.kilometers)).font(.title2.bold().monospacedDigit())
                            ProgressView(value: min(1, tracker.isTracking ? tracker.distanceMeters / max(1, workout.kilometers * 1000) : 0)).tint(.runAccent)
                            Text(workout.explanation).font(.caption).foregroundStyle(.secondary)
                        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                    }
                    HeartRatePanel(monitor: heartMonitor)
                    DisclosureGroup(isExpanded: $showTrainingTools) {
                        VStack(alignment: .leading, spacing: 14) {
                            paceCoach
                            IntervalCoach(plan: $intervalPlan, elapsed: tracker.elapsedSeconds, tracking: tracker.isTracking)
                            HStack(spacing: 12) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 38, height: 38)
                                    .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Голосовые уведомления")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Озвучивать каждый километр")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 10)

                                Toggle("", isOn: $kilometerVoiceEnabled)
                                    .labelsHidden()
                                    .fixedSize()
                                    .tint(Color.runAccent)
                                    .accessibilityLabel("Голосовые уведомления")
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 10) {
                                Label("Питание и питьё", systemImage: "drop.fill")
                                    .font(.subheadline.weight(.semibold))
                                Toggle("Напоминания о питье", isOn: $waterReminderEnabled).tint(.runAccent)
                                if waterReminderEnabled {
                                    Picker("Интервал питья", selection: $waterReminderMinutes) {
                                        ForEach([10, 15, 20, 25, 30, 45, 60], id: \.self) { minutes in
                                            Text("\(minutes) мин").tag(minutes)
                                        }
                                    }.pickerStyle(.menu)
                                }
                                Divider()
                                Toggle("Напоминания о питании", isOn: $foodReminderEnabled).tint(.runAccent)
                                if foodReminderEnabled {
                                    Picker("Интервал питания", selection: $foodReminderMinutes) {
                                        ForEach([15, 20, 30, 40, 45, 60, 90], id: \.self) { minutes in
                                            Text("\(minutes) мин").tag(minutes)
                                        }
                                    }.pickerStyle(.menu)
                                }
                                Text("Голосовые напоминания по времени движения, без интернета. Интервалы выбираешь сам; на паузе отсчёт останавливается.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
                            .disabled(tracker.isTracking)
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
                        Picker("Маршрут", selection: $selectedRouteID) {
                            Text("Без маршрута").tag(UUID?.none)
                            ForEach(routeStore.routes) { route in
                                Text(route.name).tag(Optional(route.id))
                            }
                        }.pickerStyle(.menu)
                    }
                    HStack {
                        Button { showOfflineMaps = true } label: {
                            Label("Офлайн-карты", systemImage: "square.and.arrow.down")
                        }
                        Spacer()
                        Menu {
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
                            Label(mapModeTitle, systemImage: mapModeIcon)
                                .font(.subheadline.weight(.semibold))
                        }
                        .accessibilityLabel("Режим карты")
                    }
                    .font(.subheadline)

                    if runMapMode == "automatic" && !networkMonitor.isConnected {
                        Label("Интернет недоступен — используется офлайн-карта", systemImage: "wifi.slash")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if isOfflineMapActive {
                        OfflineRunMap(coordinates: tracker.routeCoordinates, planned: selectedRoute?.coordinates.map(\.coordinate) ?? [], location: locationService.coordinate)
                            .frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                    Map(position: $runMapPosition) {
                        if let route = selectedRoute {
                            MapPolyline(coordinates: route.coordinates.map(\.coordinate))
                                .stroke(.gray, style: StrokeStyle(lineWidth: 4, dash: [7, 5]))
                        }
                        if let userCoordinate = locationService.coordinate {
                            Annotation("", coordinate: userCoordinate, anchor: .center) {
                                UserLocationMapDot()
                            }
                        }

                        if tracker.routeCoordinates.count > 1 {
                            MapPolyline(coordinates: tracker.routeCoordinates)
                                .stroke(.black.opacity(0.55), lineWidth: 10)
                            MapPolyline(coordinates: tracker.routeCoordinates)
                                .stroke(Color.runAccent, lineWidth: 4)
                        }

                        ForEach(RouteGeometry.kilometerMarkers(for: tracker.points)) { marker in
                            Annotation("\(marker.kilometer) км", coordinate: marker.coordinate, anchor: .center) {
                                KilometerMapBadge(kilometer: marker.kilometer)
                            }
                        }
                    }
                    .mapStyle(satelliteMapEnabled ? .imagery : .standard)

                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(alignment: .topTrailing) {
                        VStack(spacing: 8) {
                            MapLayerPicker(isSatellite: $satelliteMapEnabled)
                            Button {
                                if let point = locationService.coordinate {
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
                    if tracker.isRecoveredSession {
                        Label(
                            "Найдена незавершённая тренировка. Запись восстановлена и поставлена на паузу.",
                            systemImage: "arrow.uturn.backward.circle"
                        )
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack(spacing: 10) {
                        metric(title: "Расстояние", value: String(format: "%.2f", tracker.distanceMeters / 1_000), unit: "км")
                        metric(title: "Время", value: Self.timeString(tracker.elapsedSeconds), unit: "")
                    }

                    HStack(spacing: 10) {
                        metric(title: "Средний темп", value: Self.paceString(
                            tracker.distanceMeters >= 10
                                ? tracker.elapsedSeconds / (tracker.distanceMeters / 1_000)
                                : nil
                        ), unit: "мин/км")
                        metric(title: "Текущий темп", value: Self.paceString(tracker.currentPaceSecondsPerKilometer()), unit: "мин/км")
                    }

                    if let route = selectedRoute {
                        let remaining = max(0, route.distanceMeters - tracker.distanceMeters)
                        HStack(spacing: 10) {
                            metric(title: "Осталось", value: String(format: "%.2f", remaining / 1000), unit: "км")
                            metric(title: "Прогноз финиша", value: tracker.distanceMeters > 50 ? Self.timeString(tracker.elapsedSeconds + remaining * tracker.elapsedSeconds / tracker.distanceMeters) : "—", unit: "общее время")
                        }
                    }
                    if tracker.isTracking {
                        HStack(spacing: 12) {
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
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { tracker.start(targetDistance: selectedRoute?.distanceMeters) }
                        } label: {
                            Label("Начать тренировку", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .modifier(RunGlassButton(prominent: true))
                        .tint(.runAccent)
                        .foregroundStyle(.black)
                        .changeEffect(.shine(duration: 0.8), value: selectedTab, isEnabled: !reduceMotion)
                    }

                    Text("Запись GPS работает без мобильного интернета. Не закрывай приложение принудительно во время тренировки.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .confirmationDialog("Завершить тренировку?", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Сохранить и завершить", role: .destructive) {
                    if let run = tracker.finish(save: { store.add($0) }) { finishCount += 1; completedRun = run }
                }
                Button("Продолжить запись", role: .cancel) {}
            }
            .sheet(isPresented: $showPaceSettings) { paceSettings }
            .navigationTitle("Тренировка")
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
                                RunDetailView(run: run, locationService: locationService)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.headline)
                                    HStack {
                                        Text(String(format: "%.2f км", run.distanceKilometers))
                                        Text(Self.timeString(run.duration))
                                        Text("\(Self.paceString(run.averagePaceSecondsPerKilometer)) /км")
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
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
        return store.runs.filter { interval.contains($0.startedAt) }
    }

    private var statisticsScreen: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    TrainingInsights(runs: store.runs)
                    if !store.runs.isEmpty { RunHeatmap(runs: store.runs) }
                    RunBackupView(store: store)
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
        let total = max(0, Int(seconds))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%02d:%02d", minutes, remainder)
    }

    static func paceString(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct RunDetailView: View {
    let run: RunRecord
    @ObservedObject var locationService: SharedLocationService
    @AppStorage("runTrackerSatelliteMap") private var satelliteMapEnabled = false
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var shareURL: URL?
    @State private var exportError: String?
    @State private var showFlyover = false

    private var coordinates: [CLLocationCoordinate2D] {
        run.points.map(\.coordinate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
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

                HStack {
                    detailMetric("Расстояние", String(format: "%.2f км", run.distanceKilometers))
                    detailMetric("Время", ContentView.timeString(run.duration))
                }
                HStack {
                    detailMetric("Средний темп", "\(ContentView.paceString(run.averagePaceSecondsPerKilometer)) мин/км")
                    detailMetric("Точек GPS", "\(run.points.count)")
                }

                Button {
                    showFlyover = true
                } label: {
                    Label("3D-пролёт по маршруту", systemImage: "play.rectangle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .modifier(RunGlassButton(prominent: true))
                .disabled(!run.hasPlaybackData)

                if !run.hasPlaybackData {
                    Text("Для пролёта нужны сохранённые GPS-координаты и время прохождения маршрута.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !run.kilometerSplits.isEmpty {
                    Text("Темп по километрам").font(.headline)
                    Chart(run.kilometerSplits) { split in
                        BarMark(x: .value("Км", split.kilometer), y: .value("Мин/км", split.seconds / 60))
                            .foregroundStyle(Color.runAccent)
                    }.frame(height: 160)
                }

                if run.points.count > 1 {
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

                if !run.kilometerSplits.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Отрезки по километрам")
                            .font(.headline)
                        ForEach(run.kilometerSplits) { split in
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
        .fullScreenCover(isPresented: $showFlyover) {
            RunPlaybackView(run: run)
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
                    Image(systemName: "square.and.arrow.up")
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

import SwiftUI
import AVFoundation

struct RunSettingsView: View {
    @ObservedObject var store: RunStore
    @ObservedObject var tracker: LocationTrackingManager
    @AppStorage("kilometerVoiceEnabled") private var kilometerVoiceEnabled = true
    @AppStorage("eventVoiceEnabled") private var eventVoice = true
    @AppStorage("intervalVoiceEnabled") private var intervalVoice = true
    @AppStorage("runSound") private var sound = true
    @AppStorage("runMiles") private var miles = false
    @AppStorage("dashboardMetric") private var metric = 0
    @AppStorage("runGlassEnabled") private var glass = true
    @AppStorage("launchVibration") private var vibration = true
    @AppStorage("hideRunMap") private var hideRunMap = false
    var body: some View {
        Form {
            Section {
                Toggle("Жидкое стекло", isOn: $glass)
                Toggle("Вибрация", isOn: $vibration)
            } header: { Text("Оформление") } footer: {
                Text("Эффект стекла применяется к кнопкам и панелям RunTracker. Системное оформление iOS может отличаться.")
            }
            Section {
                Picker("Единицы", selection: $miles) {
                    Text("Километры").tag(false)
                    Text("Мили").tag(true)
                }.disabled(tracker.isTracking)
                Picker("Третье поле", selection: $metric) {
                    Text("Текущий темп").tag(0)
                    Text("Средний темп").tag(1)
                    Text("Скорость").tag(2)
                }
                NavigationLink { DemoWorkout() } label: { Label("Демонстрация", systemImage: "play.circle") }
                    .disabled(tracker.isTracking)
            } header: { Text("Табло и статистика") } footer: {
                Text("Тренировочные планы, целевой темп и километровые отрезки остаются в метрической системе.")
            }
            Section {
                NavigationLink { ReminderSettings(store: store, tracker: tracker) } label: {
                    Label("Уведомления", systemImage: "bell")
                }
            }
            Section("Звук") {
                Toggle("Звук тренировки", isOn: $sound)
                    .onChange(of: sound) { _, enabled in
                        if !enabled { tracker.stopSpeech() }
                    }
                if sound {
                    Toggle("Отсчёт, старт, пауза и финиш", isOn: $eventVoice)
                    Toggle("Этапы интервалов", isOn: $intervalVoice)
                    Toggle(RunUnits.current.miles ? "Озвучивать каждую милю" : "Озвучивать каждый километр", isOn: $kilometerVoiceEnabled)
                }
                NavigationLink {
                    VoiceSettings(tracker: tracker)
                } label: { Label("Голос и скорость речи", systemImage: "waveform") }
            }
            Section {
                Toggle("Скрывать карту во время бега", isOn: $hideRunMap)
            } header: { Text("Экономия заряда") } footer: {
                Text("GPS продолжает запись без интернета. Не закрывай приложение принудительно во время записи.")
            }
            Section("Карты и данные") {
                NavigationLink { OfflineMapsView() } label: { Label("Офлайн-карты", systemImage: "map") }
                NavigationLink {
                    ScrollView { RunBackupView(store: store).padding() }.navigationTitle("Резервная копия")
                } label: { Label("Резервная копия", systemImage: "externaldrive") }
                .disabled(tracker.isTracking)
            }
        }.navigationTitle("Настройки")
    }

}

struct RunPreferences: View {
    @ObservedObject var tracker: LocationTrackingManager
    @AppStorage("waterReminderEnabled") private var waterReminderEnabled = false
    @AppStorage("waterReminderMinutes") private var waterReminderMinutes = 20
    @AppStorage("foodReminderEnabled") private var foodReminderEnabled = false
    @AppStorage("foodReminderMinutes") private var foodReminderMinutes = 40


    var body: some View {
        Form {
            Section("Подсказки и датчики") {
                StepRecoverySetting(tracker: tracker).disabled(tracker.isTracking)
            }
            Section("Питьё и питание") {
                Toggle("Напоминать о питье", isOn: $waterReminderEnabled)
                if waterReminderEnabled {
                    interval("Питьё", $waterReminderMinutes, [10, 15, 20, 25, 30, 45, 60])
                }
                Toggle("Напоминать о питании", isOn: $foodReminderEnabled)
                if foodReminderEnabled {
                    interval("Питание", $foodReminderMinutes, [15, 20, 30, 40, 45, 60, 90])
                }
            }.disabled(tracker.isTracking)
        }.navigationTitle("Параметры бега")
    }

    private func interval(_ title: String, _ selection: Binding<Int>, _ options: [Int]) -> some View {
        Picker(title, selection: selection) {
            ForEach(options, id: \.self) { Text("\($0) мин").tag($0) }
        }
    }
}

extension RunningShoe {
    static func decode(_ data: Data) -> [RunningShoe] {
        (try? JSONDecoder().decode([RunningShoe].self, from: data)) ?? []
    }
}

struct ShoeMenu: View {
    let shoes: [RunningShoe]
    let selected: RunningShoe?
    let change: (RunningShoe?) -> Void
    var body: some View {
        if !shoes.isEmpty {
            Menu {
                Button("Без пары") { change(nil) }
                ForEach(shoes) { shoe in
                    Button { change(shoe) } label: {
                        if selected?.id == shoe.id { Label(shoe.name, systemImage: "checkmark") }
                        else { Text(shoe.name) }
                    }
                }
            } label: {
                HStack {
                    Label(selected?.name ?? "Без пары", systemImage: "shoe.2")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }.accessibilityLabel("Кроссовки").accessibilityValue(selected?.name ?? "Без пары")
        }
    }
}

struct ShoeCollection: View {
    @ObservedObject var store: RunStore
    @AppStorage("runningShoes") private var data = Data()
    @AppStorage("selectedRunningShoe") private var active = ""
    @State private var adding = false
    private var shoes: [RunningShoe] {
        RunningShoe.collection(RunningShoe.decode(data), runs: store.runs)
    }

    var body: some View {
        List {
            Section {
                Button { adding = true } label: { Label("Добавить пару", systemImage: "plus.circle.fill") }
                if !shoes.isEmpty {
                    Button { active = "" } label: {
                        HStack {
                            Text("Без пары")
                            Spacer()
                            if active.isEmpty { Image(systemName: "checkmark") }
                        }
                    }
                }
                ForEach(shoes) { shoe in
                    Button { active = shoe.id.uuidString } label: {
                        HStack {
                            ShoePhoto(id: shoe.id)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(shoe.name).font(.headline)
                                Text(String(format: "%.1f км", shoe.mileage(in: store.runs)))
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if active == shoe.id.uuidString { Image(systemName: "checkmark") }
                        }
                    }
                    .swipeActions {
                        if !store.runs.contains(where: { $0.shoe?.id == shoe.id }) {
                            Button("Удалить", role: .destructive) {
                                if let encoded = try? JSONEncoder().encode(shoes.filter { $0.id != shoe.id }) {
                                    ShoePictures.remove(shoe.id)
                                    data = encoded
                                    if active == shoe.id.uuidString { active = "" }
                                }
                            }
                        }
                    }
                }
            } footer: {
                Text("Выбранная пара применяется к следующим пробежкам. Для прошлых тренировок выбери пару в истории.")
            }
        }
        .navigationTitle("Мои кроссовки")
        .sheet(isPresented: $adding) {
            AddShoe(existing: shoes) { shoe in
                if let encoded = try? JSONEncoder().encode(shoes + [shoe]) {
                    data = encoded
                    active = shoe.id.uuidString
                }
            }
        }
    }
}

private struct VoiceSettings: View {
    @ObservedObject var tracker: LocationTrackingManager
    @AppStorage("sayDistance") private var sayDistance = true
    @AppStorage("sayTime") private var sayTime = true
    @AppStorage("sayPace") private var sayPace = true
    @AppStorage("runVoiceIdentifier") private var selected = ""
    @AppStorage("runVoiceSpeed") private var speed = 1.0
    @Environment(\.scenePhase) private var phase
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @AppStorage("runSound") private var sound = true
    @State private var sample: KilometerVoice?

    private var current: AVSpeechSynthesisVoice? { KilometerVoice.resolve(selected, in: voices) }

    var body: some View {
        Form {
            Section {
                if selected.isEmpty { Text("Евгений · низкий мужской").font(.headline) }
                else if let current { Text(description(current)).font(.headline) }
                else { Text("Русский голос недоступен.") }
                LabeledContent("Скорость речи", value: String(format: "%.2f×", speed))
                Slider(value: $speed, in: 0.8...1.2, step: 0.05)
                    .accessibilityLabel("Скорость речи")
                Button {
                    if sample == nil { sample = KilometerVoice() }
                    sample?.stop()
                    if let sample { sample.speak("Тренировка началась. Дистанция: 1 километр. Время: 5 минут.") }
                } label: {
                    Label("Послушать", systemImage: "speaker.wave.2.fill")
                }.disabled(tracker.isTracking || (!selected.isEmpty && current == nil) || !sound)
            } header: { Text("Сейчас звучит") } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    if !sound { Text("Для прослушивания включи звук тренировки.") }
                    if tracker.isTracking { Text("Прослушивание доступно после завершения тренировки.") }
                }
            }
            Section {
                Button { selected = "" } label: {
                    choice("Евгений · низкий мужской · офлайн", id: "")
                }
                ForEach(voices, id: \.identifier) { voice in
                    Button { selected = voice.identifier } label: {
                        choice(description(voice), id: voice.identifier)
                    }
                }
            } header: { Text("Русские голоса") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !selected.isEmpty && !voices.contains(where: { $0.identifier == selected }) {
                        Text("Выбранный голос недоступен. Временно включён автоматический подбор.")
                    }
                    Text("Евгений работает офлайн. Записи созданы с помощью Silero TTS (v5_3_ru, CC BY-NC 4.0). Остальные голоса предоставляет iOS.")
                }
            }
            Section {
                Toggle("Дистанция", isOn: $sayDistance)
                Toggle("Время", isOn: $sayTime)
                Toggle("Средний темп", isOn: $sayPace)
            } header: { Text("Содержание сообщения") } footer: {
                if !sayDistance && !sayTime && !sayPace { Text("Сообщения о пройденной дистанции отключены.") }
            }
        }
        .navigationTitle("Голос и скорость речи")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { voices = KilometerVoice.russianVoices() }
        .onChange(of: phase) { _, value in
            if value == .active { voices = KilometerVoice.russianVoices() }
            else { sample?.stop() }
        }
        .onChange(of: selected) { _, _ in sample?.stop() }
        .onChange(of: speed) { _, _ in sample?.stop() }
        .onDisappear { sample?.stop() }
    }

    private func choice(_ name: String, id: String) -> some View {
        HStack {
            Text(name).multilineTextAlignment(.leading)
            Spacer()
            if selected == id { Image(systemName: "checkmark") }
        }.accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    private func description(_ voice: AVSpeechSynthesisVoice) -> String {
        var labels = [voice.name]
        if KilometerVoice.isMale(voice) { labels.append("мужской") }
        if voice.gender == .female { labels.append("женский") }
        if voice.quality == .premium { labels.append("премиум") }
        if voice.quality == .enhanced { labels.append("улучшенный") }
        return labels.joined(separator: " · ")
    }
}

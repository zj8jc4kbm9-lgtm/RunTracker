import SwiftUI

struct RunSettingsView: View {
    @ObservedObject var store: RunStore
    @ObservedObject var tracker: LocationTrackingManager
    @AppStorage("hideRunMap") private var hideRunMap = false
    var body: some View {
        Form {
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
    @AppStorage("kilometerVoiceEnabled") private var kilometerVoiceEnabled = true
    @AppStorage("waterReminderEnabled") private var waterReminderEnabled = false
    @AppStorage("waterReminderMinutes") private var waterReminderMinutes = 20
    @AppStorage("foodReminderEnabled") private var foodReminderEnabled = false
    @AppStorage("foodReminderMinutes") private var foodReminderMinutes = 40


    var body: some View {
        Form {
            Section("Подсказки и датчики") {
                Toggle("Озвучивать каждый километр", isOn: $kilometerVoiceEnabled)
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

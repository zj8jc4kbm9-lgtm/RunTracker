import SwiftUI
import UserNotifications
import UIKit

@MainActor
final class RunReminders: ObservableObject {
    static let shared = RunReminders()
    @Published private(set) var denied = false
    @Published private(set) var failed = false
    private let center = UNUserNotificationCenter.current()
    private var update: Task<Void, Never>?
    private let identifiers = (1...7).map { "runtracker.weekday.\($0)" } + RunNotice.Kind.allCases.map(\.id)

    // Serialize writes so a late authorization response cannot restore an old schedule.
    func sync(tracking: Bool, runs: [RunRecord], request: Bool = false) {
        let defaults = UserDefaults.standard
        let enabled = defaults.bool(forKey: "runReminderEnabled")
        let selected = RunNotice.Kind.allCases.filter { defaults.bool(forKey: $0.id) }
        let inactive = tracking || (!enabled && selected.isEmpty)
        let days = defaults.object(forKey: "runReminderDays") as? Int ?? 42
        let minutes = defaults.object(forKey: "runReminderMinutes") as? Int ?? 1080
        let previous = update
        previous?.cancel()
        failed = false
        if inactive {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
        }
        update = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            if inactive {
                center.removePendingNotificationRequests(withIdentifiers: identifiers)
                return
            }
            do {
                if request {
                    _ = try await center.requestAuthorization(options: [.alert, .sound])
                }
                let settings = await center.notificationSettings()
                guard !Task.isCancelled else { return }
                denied = settings.authorizationStatus == .denied
                if denied || settings.authorizationStatus == .notDetermined {
                    center.removePendingNotificationRequests(withIdentifiers: identifiers)
                    return
                }
                for weekday in 1...7 {
                    guard !Task.isCancelled else { return }
                    let id = identifiers[weekday - 1]
                    guard enabled, days & (1 << (weekday - 1)) != 0 else {
                        center.removePendingNotificationRequests(withIdentifiers: [id])
                        continue
                    }
                    var date = DateComponents()
                    date.weekday = weekday
                    date.hour = minutes / 60
                    date.minute = minutes % 60
                    let content = UNMutableNotificationContent()
                    content.title = "Время для пробежки"
                    content.body = "Открой RunTracker, когда будешь готов к старту."
                    content.sound = .default
                    let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
                    try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                }
                let calendar = Calendar.current
                let planned = selected.isEmpty ? [] : RunNotice.plan(
                    runs: runs, now: Date(), calendar: calendar,
                    goalKM: defaults.object(forKey: "weeklyDistanceGoal") as? Double ?? 40,
                    miles: RunUnits.current.miles)
                for kind in RunNotice.Kind.allCases {
                    guard !Task.isCancelled else { return }
                    guard selected.contains(kind), let notice = planned.first(where: { $0.kind == kind }) else {
                        center.removePendingNotificationRequests(withIdentifiers: [kind.id])
                        continue
                    }
                    let content = UNMutableNotificationContent()
                    content.title = notice.title
                    content.body = notice.body
                    content.sound = .default
                    let date = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: notice.date)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
                    try await center.add(UNNotificationRequest(identifier: kind.id, content: content, trigger: trigger))
                }
            } catch {
                if !Task.isCancelled {
                    center.removePendingNotificationRequests(withIdentifiers: identifiers)
                    failed = true
                }
            }
        }
    }
}

struct ReminderSettings: View {
    @ObservedObject var store: RunStore
    @AppStorage(RunNotice.Kind.summary.id) private var summary = false
    @AppStorage(RunNotice.Kind.goal.id) private var goal = false
    @AppStorage(RunNotice.Kind.inactivity.id) private var inactivity = false
    private var anyEnabled: Bool { enabled || summary || goal || inactivity }
    @ObservedObject var tracker: LocationTrackingManager
    @ObservedObject private var reminders = RunReminders.shared
    @AppStorage("runReminderEnabled") private var enabled = false
    @AppStorage("runReminderMinutes") private var minutes = 1080
    @AppStorage("runReminderDays") private var days = 42
    @Environment(\.openURL) private var openURL
    private let names = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
    private let full = ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"]

    var body: some View {
        Form {
            Section {
                Toggle("Напоминать о пробежке", isOn: $enabled)
                    .disabled(tracker.isTracking && !enabled)
                    .onChange(of: enabled) { _, value in
                        reminders.sync(tracking: tracker.isTracking, runs: store.runs, request: value)
                    }
                if enabled {
                    DatePicker("Время", selection: Binding(get: {
                        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
                    }, set: { date in
                        let c = Calendar.current
                        minutes = c.component(.hour, from: date) * 60 + c.component(.minute, from: date)
                    }), displayedComponents: .hourAndMinute)
                    .onChange(of: minutes) { _, _ in reminders.sync(tracking: tracker.isTracking, runs: store.runs) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 2)]) {
                        ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { i in
                            let bit = 1 << i
                            let active = days & bit != 0
                            Button {
                                if days != bit { days ^= bit }
                            } label: {
                                Text(names[i]).font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
                                    .foregroundStyle(active ? Color.black : Color.primary)
                                    .background(active ? Color.runAccent : Color.secondary.opacity(0.1), in: Circle())
                            }.buttonStyle(.plain)
                                .accessibilityLabel(full[i])
                                .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }.onChange(of: days) { _, _ in reminders.sync(tracking: tracker.isTracking, runs: store.runs) }
                }
            } footer: {
                Text("По местному времени, без интернета. Во время записи и на паузе напоминания отключены.")
            }
            Section {
                option("Итоги недели", $summary)
                option("Остаток до недельной цели", $goal)
                option("Перерыв в тренировках", $inactivity)
            } header: {
                Text("По данным пробежек")
            } footer: {
                Text("Итоги — в последний день недели в 20:00. Остаток до цели — за два дня до этого в 17:00, если на неделе уже были пробежки. После перерыва — один раз на пятый день в 11:00.")
            }
            if anyEnabled && reminders.denied {
                Section {
                    Text("Уведомления для RunTracker отключены в iOS.")
                    Button("Открыть настройки iPhone") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            } else if anyEnabled && reminders.failed {
                Button("Повторить настройку уведомлений") {
                    reminders.sync(tracking: tracker.isTracking, runs: store.runs, request: true)
                }
            }
        }.navigationTitle("Напоминания").navigationBarTitleDisplayMode(.inline)
    }

    private func option(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value)
            .disabled(tracker.isTracking && !value.wrappedValue)
            .onChange(of: value.wrappedValue) { _, on in
                reminders.sync(tracking: tracker.isTracking, runs: store.runs, request: on)
            }
    }
}

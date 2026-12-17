import SwiftUI
import CoreMotion
import CoreLocation

struct GPSStatus: View {
    @ObservedObject var tracker: LocationTrackingManager
    @ObservedObject var preview: SharedLocationService

    private var reading: (String, Color) {
        if tracker.isPaused { return ("GPS · пауза", .secondary) }
        if preview.authorizationStatus == .denied || preview.authorizationStatus == .restricted {
            return ("Геопозиция выключена", .red)
        }
        if tracker.signalLost { return ("Нет надёжного сигнала GPS", .orange) }
        let fix = tracker.isTracking ? tracker.lastFix : preview.lastFix
        guard let fix, fix.horizontalAccuracy.isFinite, fix.horizontalAccuracy >= 0,
              (-2...DistanceFilter.gapSeconds).contains(Date().timeIntervalSince(fix.timestamp)) else {
            return ("Поиск GPS…", .orange)
        }
        let meters = Int(ceil(min(9999, fix.horizontalAccuracy)))
        if fix.horizontalAccuracy > DistanceFilter.maxAccuracy { return ("GPS слабый · ±\(meters) м", .orange) }
        if meters > 10 { return ("GPS средний · ±\(meters) м", .orange) }
        return ("GPS готов · ±\(meters) м", .green)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let status = reading
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Circle().fill(status.1).frame(width: 8, height: 8)
                    Text(status.0).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                if !tracker.isTracking {
                    if preview.authorizationStatus == .denied || preview.authorizationStatus == .restricted {
                        Text("Проверь доступ к геопозиции в настройках iPhone.")
                    } else if status.1 == .orange {
                        Text("Для точного старта дождись зелёного индикатора на открытом месте.")
                    }
                } else {
                    if tracker.signalLost {
                        Text("Время идёт. Проверим пропуск при возврате GPS, на паузе или на финише.")
                    }
                    if tracker.motionUnavailable {
                        Text("Шагомер недоступен. Проверь доступ к движению и фитнесу.")
                    }
                    if let note = tracker.recoveryNote { Text(note) }
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

struct StepRecoverySetting: View {
    @ObservedObject var tracker: LocationTrackingManager
    @State private var confirmReset = false
    @AppStorage("stepRecovery") private var enabled = false
    @State private var motion = CMPedometer()
    @State private var unavailable = false
    var body: some View {
        if CMPedometer.isStepCountingAvailable() {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Шагомер и датчики движения", isOn: $enabled)
                    .font(.subheadline.weight(.semibold))
                Text(unavailable ? "Разреши доступ к движению и фитнесу в настройках iPhone." :
                    "При слабом GPS учитываем частоту шагов и движение iPhone. Пропуски дольше 12 секунд оцениваем по шагомеру.")
                    .font(.caption).foregroundStyle(.secondary)
                if enabled || tracker.profile.count > 0 {
                    Divider().padding(.vertical, 3)
                    HStack {
                        Label("Профиль шага", systemImage: "figure.run")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if tracker.profile.count > 0 {
                            Button("Сбросить") { confirmReset = true }
                                .buttonStyle(.borderless).font(.caption)
                        }
                    }
                    if enabled {
                        Text("Сохранено участков: \(tracker.profile.count). Для каждого темпа нужны минимум три ровных участка с хорошим GPS.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Профиль хранится на этом iPhone без координат. Сброс не удалит тренировки.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .confirmationDialog("Сбросить профиль шага?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Сбросить профиль", role: .destructive) { tracker.clearProfile() }
                Button("Отмена", role: .cancel) {}
            }
            .onAppear {
                let access = CMPedometer.authorizationStatus()
                unavailable = enabled && (access == .denied || access == .restricted)
            }
            .onChange(of: enabled) { _, on in
                unavailable = false
                guard on else { return }
                let now = Date()
                motion.queryPedometerData(from: now.addingTimeInterval(-1), to: now) { _, _ in
                    Task { @MainActor in
                        let access = CMPedometer.authorizationStatus()
                        unavailable = access == .denied || access == .restricted
                    }
                }
            }
        }
    }
}

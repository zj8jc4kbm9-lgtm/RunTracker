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
        let fix = tracker.isTracking ? tracker.lastFix : preview.lastFix
        guard let fix, Date().timeIntervalSince(fix.timestamp) <= DistanceFilter.gapSeconds else {
            return (tracker.signalLost ? "Нет свежего сигнала GPS" : "Поиск GPS…", .orange)
        }
        let meters = Int(ceil(min(9999, fix.horizontalAccuracy)))
        if meters > 25 { return ("GPS слабый · ±\(meters) м", .orange) }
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
                    Text("Для точного старта дождись зелёного индикатора на открытом месте.")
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
    @AppStorage("stepRecovery") private var enabled = false
    @State private var motion = CMPedometer()
    @State private var unavailable = false
    var body: some View {
        if CMPedometer.isStepCountingAvailable() {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Шагомер при потере GPS", isOn: $enabled)
                    .font(.subheadline.weight(.semibold))
                Text(unavailable ? "Разреши доступ к движению и фитнесу в настройках iPhone." :
                    "Для пропусков дольше 12 секунд используем шаги и длину шага. Оценка останется на iPhone и будет отмечена в истории.")
                    .font(.caption).foregroundStyle(.secondary)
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

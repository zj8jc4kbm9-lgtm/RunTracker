import SwiftUI

struct RunDashboard: View {
    @ObservedObject var tracker: LocationTrackingManager
    let target: Double?
    var body: some View {
        RunReadings(meters: tracker.isTracking ? tracker.distanceMeters : 0,
                    seconds: tracker.isTracking ? tracker.elapsedSeconds : 0,
                    current: tracker.isTracking ? tracker.currentPaceSecondsPerKilometer() : nil,
                    target: target, tracking: tracker.isTracking)
    }
}

struct RunReadings: View {
    let meters: Double
    let seconds: Double
    let current: Double?
    let target: Double?
    let tracking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("runMiles") private var miles = false
    @AppStorage("dashboardMetric") private var metric = 0
    @State private var temporary: Int?
    private var units: RunUnits { RunUnits(miles: miles) }
    private var choice: Int { temporary ?? metric }
    private var value: String {
        if choice == 2 {
            guard let current, current > 0 else { return "—" }
            return String(format: "%.1f", 3600 / current * 1000 / units.meters)
        }
        let average = meters >= 10 ? seconds * 1000 / meters : nil
        return ContentView.paceString(units.pace(choice == 1 ? average : current))
    }
    private var title: String {
        if choice == 2 { return units.label + "/ч" }
        return (choice == 1 ? "Сред. /" : "Темп /") + units.label
    }

    var body: some View {
        VStack(spacing: 8) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                reading(units.label, String(format: "%.2f", meters / units.meters), size: 33)
                reading("Время", ContentView.timeString(seconds), size: 26)
                Button { temporary = (choice + 1) % 3 } label: {
                    reading(title, value, size: 26, toggle: true)
                        .contentShape(Rectangle())
                        .id(choice)
                        .transition(reduceMotion ? .identity : .push(from: .bottom))
                }
                .clipped()
                .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: choice)
                .buttonStyle(RunPressStyle())
                .accessibilityLabel(choice == 2 ? "Скорость" : (choice == 1 ? "Средний темп" : "Текущий темп"))
                .accessibilityValue(value)
                .accessibilityHint("Переключить темп и скорость")
            }
            if let target, target > 0 {
                VStack(spacing: 6) {
                    if tracking {
                        ProgressView(value: min(1, max(0, meters / target)))
                            .tint(Color.runAccent)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: meters)
                    }
                    Text(meters >= target ? "Цель достигнута" :
                         (tracking ? "Осталось " : "Цель ") + units.distance(target - meters))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .onChange(of: metric) { _, _ in temporary = nil }
        .padding(.horizontal, 12).padding(.vertical, 12)
        .foregroundStyle(.white)
        .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func reading(_ title: String, _ text: String, size: CGFloat, toggle: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(text).font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.52)
                .frame(height: 38, alignment: .center)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: text)
            HStack(spacing: 3) {
                Text(title)
                if toggle { Image(systemName: "arrow.left.arrow.right").font(.caption2) }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.76))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct DemoWorkout: View {
    @State private var started = Date()
    @State private var offset = 0.0
    @State private var paused = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = min(1500, offset + (paused ? 0 : max(0, context.date.timeIntervalSince(started)) * 20))
            let distance = elapsed * 5000 / 1500
            VStack(spacing: 20) {
                Label("Демо · без записи GPS", systemImage: "play.circle").font(.headline)
                RunReadings(meters: distance, seconds: elapsed, current: 300, target: 5000, tracking: true)
                Text("Пример на 5 км с ускорением в 20 раз. Нажми на темп, чтобы сменить показатель.")
                    .foregroundStyle(.secondary)
                HStack {
                    if elapsed < 1500 {
                        Button(paused ? "Продолжить" : "Пауза") {
                            offset = elapsed
                            started = Date()
                            paused.toggle()
                        }.buttonStyle(.borderedProminent)
                    }
                    Button("Сначала") { offset = 0; started = Date(); paused = false }.buttonStyle(.bordered)
                }
                Text("Пробежка не попадёт в историю и статистику.").font(.footnote)
            }.padding().multilineTextAlignment(.center)
        }.navigationTitle("Демонстрация").navigationBarTitleDisplayMode(.inline)
    }
}

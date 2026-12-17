import SwiftUI

struct RunDashboard: View {
    @ObservedObject var tracker: LocationTrackingManager
    let target: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var meters: Double { tracker.isTracking ? tracker.distanceMeters : 0 }
    private var seconds: Double { tracker.isTracking ? tracker.elapsedSeconds : 0 }
    private var status: String {
        if tracker.isFinishing { return "Сохранение" }
        if tracker.isPaused { return "Пауза" }
        return tracker.isTracking ? "На дистанции" : "До старта"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: tracker.isPaused ? "pause.fill" : "figure.run")
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(tracker.isTracking ? Color.runAccent : .white)
                    Text(status).contentTransition(.opacity)
                    Spacer()
                    if let target, target > 0 {
                        Text(String(format: "Цель %.2f км", target / 1000))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .font(.subheadline.weight(.semibold))
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: status)

                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 12))
                layout {
                    HStack(alignment: .lastTextBaseline, spacing: 5) {
                        number(String(format: "%.2f", meters / 1000), size: 52)
                        Text("км").font(.headline).foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    number(ContentView.timeString(seconds), size: 30)
                        .accessibilityLabel("Время " + ContentView.timeString(seconds))
                }

                let split = Int(meters / 1000)
                let progress = (meters / 1000) - Double(split)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.19))
                        Capsule().fill(Color.runAccent)
                            .frame(width: geo.size.width * CGFloat(progress))
                            .animation(reduceMotion ? nil : .linear(duration: 0.4), value: progress)
                            .id(split)
                        HStack(spacing: 0) {
                            ForEach(0..<10, id: \.self) { i in
                                Spacer()
                                if i < 9 { Rectangle().fill(Color.runPanel).frame(width: 2) }
                            }
                        }
                    }
                }.frame(height: 6).accessibilityHidden(true)
                HStack {
                    Text("Километр \(split + 1)")
                    Spacer()
                    Text("\(Int(progress * 1000)) / 1000 м")
                }.font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.78))
            }
            .padding(18).foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(white: 0.17), Color.runPanel], startPoint: .topLeading, endPoint: .bottomTrailing))
            let paceLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            paceLayout {
                pace("Текущий темп", tracker.currentPaceSecondsPerKilometer())
                Divider()
                pace("Средний темп", meters >= 10 ? seconds * 1000 / meters : nil)
            }.fixedSize(horizontal: false, vertical: true).padding(14)
        }
        .background(Color(white: 0.96))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.black.opacity(0.06)))
    }

    private func number(_ text: String, size: CGFloat) -> some View {
        Text(text).font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.52)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: text)
    }

    private func pace(_ title: String, _ value: Double?) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                number(ContentView.paceString(value), size: 25)
                Text("/км").font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

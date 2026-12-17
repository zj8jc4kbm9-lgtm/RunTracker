import SwiftUI
import Pow

extension View {
    func runGlassCircle() -> some View { modifier(RunCircleStyle()) }
    func runPanelSurface(radius: CGFloat = 0) -> some View { modifier(RunSurface(radius: radius)) }
}

private struct RunSurface: ViewModifier {
    let radius: CGFloat
    init(radius: CGFloat) { self.radius = radius }
    @AppStorage("runGlassEnabled") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if enabled && !reduceTransparency {
            content.background(.regularMaterial, in: shape)
        } else {
            content.background(Color(uiColor: .systemBackground), in: shape)
        }
    }
}

private struct RunCircleStyle: ViewModifier {
    @AppStorage("runGlassEnabled") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if !enabled || reduceTransparency {
            content.background(Color(uiColor: .systemBackground), in: Circle())
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content.background(.regularMaterial, in: Circle())
        }
    }
}
struct RunGlassButton: ViewModifier {
    var prominent = false
    @AppStorage("runGlassEnabled") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    init(prominent: Bool = false) { self.prominent = prominent }
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), enabled, !reduceTransparency {
            if prominent { content.buttonStyle(.glassProminent) }
            else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) }
            else { content.buttonStyle(.bordered) }
        }
    }
}
struct RunFinishPresentation: View {
    let run: RunRecord
    let history: [RunRecord]
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var reveal = false
    @State private var celebrate = 0
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 62, weight: .light))
                    .foregroundStyle(Color.runAccent)
                    .changeEffect(.spray { Image(systemName: "sparkle").foregroundStyle(Color.runAccent) }, value: celebrate, isEnabled: !reduceMotion)
                Text("Тренировка завершена").font(.title2.bold())
                routeDrawing
                    .frame(height: 230)
                    .padding(18)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 28))
                VStack(spacing: 7) {
                    Text("РАССТОЯНИЕ").font(.caption.weight(.bold)).tracking(3).foregroundStyle(.secondary)
                    Text(String(format: "%.2f", run.distanceMeters / RunUnits.current.meters * Double(progress)))
                        .font(.system(size: 68, weight: .heavy, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(RunUnits.current.label).font(.headline).foregroundStyle(.secondary)
                }
                if reveal {
                    HStack(spacing: 20) {
                        result("Время", ContentView.timeString(run.duration))
                        result("Темп", ContentView.paceString(RunUnits.current.pace(run.averagePaceSecondsPerKilometer)) + " /" + RunUnits.current.label)
                    }.transition(.movingParts.blur)
                }
                RunStoryView(run: run, history: history)
                Button(action: close) {
                    Text("Готово").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }.modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
            }.padding(24)
        }
        .task {
            if reduceMotion { progress = 1; reveal = true; return }
            withAnimation(.easeInOut(duration: 1.15)) { progress = 1 }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { reveal = true }
            celebrate += 1
        }
    }
    private func result(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).monospacedDigit().minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity).padding(12)
        .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
    }
    private var routeDrawing: some View {
        GeometryReader { geo in
            let lat = run.points.map(\.latitude)
            let lon = run.points.map(\.longitude)
            let minLat = lat.min() ?? 0
            let minLon = lon.min() ?? 0
            let cosine = max(0.01, cos(minLat * .pi / 180))
            let dx = max(0.000001, ((lon.max() ?? 0) - minLon) * cosine)
            let dy = max(0.000001, (lat.max() ?? 0) - minLat)
            let scale = min(Double(geo.size.width - 24) / dx, Double(geo.size.height - 24) / dy)
            let path = Path { p in
                for (i, point) in run.points.enumerated() {
                    let x = (point.longitude - minLon) * cosine * scale + (Double(geo.size.width) - dx * scale) / 2
                    let y = Double(geo.size.height) - ((point.latitude - minLat) * scale + (Double(geo.size.height) - dy * scale) / 2)
                    if i == 0 || point.source != nil { p.move(to: CGPoint(x: x, y: y)) }
                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            ZStack {
                path.stroke(Color.runAccent.opacity(0.13), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                path.trim(from: 0, to: progress).stroke(Color.runAccent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                if run.points.count < 2 { Image(systemName: "figure.run").font(.system(size: 54)).foregroundStyle(Color.runAccent) }
            }
        }
    }
}

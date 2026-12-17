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
    private var units: RunUnits { .current }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Тренировка завершена").font(.title2.bold())
                VStack(spacing: 12) {
                    if run.points.count > 1 {
                        routeDrawing.frame(height: 145)
                        Divider().overlay(.white.opacity(0.2))
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) {
                            distance
                            Spacer(minLength: 0)
                            metrics
                        }.fixedSize(horizontal: true, vertical: false)
                        VStack(spacing: 12) {
                            distance
                            metrics
                        }
                    }
                }
                .frame(maxWidth: .infinity).padding(16)
                .foregroundStyle(.white)
                .background(Color.runPanel, in: RoundedRectangle(cornerRadius: 24))
                RunStoryView(run: run, history: history)
                Button(action: close) {
                    Text("Готово").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }.modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
            }.padding(18)
        }
        .task(id: run.id) {
            if reduceMotion { progress = 1; return }
            withAnimation(.easeInOut(duration: 1.15)) { progress = 1 }
        }
    }

    private var distance: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text((run.distanceMeters / units.meters * Double(progress)).formatted(.number.precision(.fractionLength(2))))
                .font(.system(size: 40, weight: .heavy, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            Text(units.label).font(.subheadline)
        }.accessibilityElement(children: .combine)
    }

    private var metrics: some View {
        HStack(spacing: 14) {
            result("Время", ContentView.timeString(run.duration))
            result("Темп", ContentView.paceString(units.pace(run.averagePaceSecondsPerKilometer)) + " /" + units.label)
        }
    }

    private func result(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.headline.monospacedDigit()).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
        }.accessibilityElement(children: .combine)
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
            let position: (RoutePoint) -> CGPoint = { point in
                let x = (point.longitude - minLon) * cosine * scale + (Double(geo.size.width) - dx * scale) / 2
                let y = Double(geo.size.height) - ((point.latitude - minLat) * scale + (Double(geo.size.height) - dy * scale) / 2)
                return CGPoint(x: x, y: y)
            }
            let path = Path { p in
                for (i, point) in run.points.enumerated() {
                    let location = position(point)
                    if i == 0 || point.source != nil { p.move(to: location) }
                    else { p.addLine(to: location) }
                }
            }
            ZStack {
                path.stroke(Color.runAccent.opacity(0.13), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                path.trim(from: 0, to: progress).stroke(Color.runAccent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                if let first = run.points.first, let last = run.points.last {
                    Circle().fill(.white).frame(width: 13, height: 13).position(position(first))
                    Circle().fill(Color.runAccent).frame(width: 9, height: 9).position(position(last))
                        .opacity(Double(progress))
                }

            }
        }
    }
}

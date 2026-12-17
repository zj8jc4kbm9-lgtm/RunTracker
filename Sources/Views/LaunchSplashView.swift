import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var entered = false
    @State private var letter: CGFloat = 0
    @State private var progress: CGFloat = 0
    @State private var leaving = false
    @AppStorage("launchVibration") private var launchVibration = true
    @State private var haptics: LaunchHaptics?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                if reduceMotion {
                    Image("RunTrackerMark").resizable().scaledToFit()
                } else {
                    SummitMark(letter: letter, progress: progress)
                        .scaleEffect(1 + (1 - letter) * 0.85)
                        .offset(y: (1 - letter) * 52)
                        .opacity(entered ? 1 : 0)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 450)

        }
        .opacity(leaving ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .onChange(of: phase) { _, value in
            if value != .active { haptics?.stop() }
        }
        .onDisappear { haptics?.stop() }
        .task { @MainActor in
            do {
                if reduceMotion {
                    try await Task.sleep(for: .milliseconds(300))
                } else {
                    let feedback = launchVibration ? LaunchHaptics() : nil
                    haptics = feedback
                    feedback?.prepare()
                    withAnimation(.easeOut(duration: 0.36)) { entered = true }
                    try await Task.sleep(for: .milliseconds(340))
                    withAnimation(.timingCurve(0.2, 0.74, 0.22, 1, duration: 0.7)) { letter = 1 }
                    try await Task.sleep(for: .milliseconds(530))
                    feedback?.play()
                    withAnimation(.timingCurve(0.2, 0.06, 0.28, 1, duration: 1.02)) { progress = 1 }
                    try await Task.sleep(for: .milliseconds(1210))
                }
                let fade = reduceMotion ? 180 : 380
                withAnimation(.easeInOut(duration: Double(fade) / 1000)) { leaving = true }
                try await Task.sleep(for: .milliseconds(fade))
                onFinish()
            } catch { haptics?.stop() }
        }
    }
}

private struct SummitMark: View, Animatable {
    var letter: CGFloat
    var progress: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(letter, progress) }
        set { letter = newValue.first; progress = newValue.second }
    }

    // The light and the reveal follow the same curve in artwork coordinates.
    private static let route = Path { path in
        path.move(to: CGPoint(x: 363, y: 653))
        path.addCurve(to: CGPoint(x: 485, y: 537),
                      control1: CGPoint(x: 403, y: 606), control2: CGPoint(x: 487, y: 564))
        path.addCurve(to: CGPoint(x: 433, y: 501),
                      control1: CGPoint(x: 485, y: 519), control2: CGPoint(x: 433, y: 517))
        path.addCurve(to: CGPoint(x: 625, y: 428),
                      control1: CGPoint(x: 434, y: 466), control2: CGPoint(x: 624, y: 451))
        path.addCurve(to: CGPoint(x: 563, y: 397),
                      control1: CGPoint(x: 625, y: 414), control2: CGPoint(x: 561, y: 404))
        path.addCurve(to: CGPoint(x: 593, y: 381),
                      control1: CGPoint(x: 564, y: 391), control2: CGPoint(x: 588, y: 387))
        path.addCurve(to: CGPoint(x: 593, y: 355),
                      control1: CGPoint(x: 574, y: 372), control2: CGPoint(x: 585, y: 366))
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width, proxy.size.height) / 1024
            let point = Self.route.trimmedPath(from: 0, to: max(0.0001, progress)).currentPoint ?? .zero
            Image("RunTrackerMark")
                .resizable()
                .scaledToFit()
                .colorEffect(ShaderLibrary.summitReveal(
                    .float(Float(proxy.size.width)), .float(Float(letter)),
                    .float(Float(point.y)), .float(Float(progress))))
            let size = (24 - 14 * progress) * scale
            ZStack {
                Circle().fill(Color.runAccent.opacity(0.85))
                    .frame(width: size * 4, height: size * 4)
                    .blur(radius: size * 1.3)
                Circle().fill(.white).frame(width: size, height: size)
                    .shadow(color: .white, radius: size / 2)
            }
            .position(x: point.x * scale, y: point.y * scale)
            .opacity(Double(min(1, progress * 12, (1 - progress) * 13)))
        }
        .allowsHitTesting(false)
    }
}

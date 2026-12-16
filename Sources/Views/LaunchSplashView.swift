import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var entered = false
    @State private var progress: CGFloat = 0
    @State private var leaving = false
    @State private var haptics: LaunchHaptics?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Image("RunTrackerMark")
                .resizable()
                .scaledToFit()
                .overlay {
                    if !reduceMotion {
                        TrailLight(progress: progress)
                    }
                }
                .frame(maxWidth: 450)
                .scaleEffect(reduceMotion ? 1 : (entered ? 1.04 : 0.88))
                .blur(radius: entered || reduceMotion ? 0 : 7)
                .opacity(entered || reduceMotion ? 1 : 0)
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
                    let feedback = LaunchHaptics()
                    haptics = feedback
                    feedback.prepare()
                    withAnimation(.timingCurve(0.18, 0.72, 0.25, 1, duration: 0.75)) { entered = true }
                    try await Task.sleep(for: .milliseconds(300))
                    feedback.play()
                    withAnimation(.timingCurve(0.26, 0.12, 0.44, 1, duration: 1.24)) { progress = 1 }
                    try await Task.sleep(for: .milliseconds(1390))
                }
                let fade = reduceMotion ? 180 : 380
                withAnimation(.easeInOut(duration: Double(fade) / 1000)) { leaving = true }
                try await Task.sleep(for: .milliseconds(fade))
                onFinish()
            } catch { haptics?.stop() }
        }
    }
}

private struct TrailLight: View, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    // Centreline in the original 1024 px artwork. The path only positions
    // the light, so the trail and mountain remain the actual source image.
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

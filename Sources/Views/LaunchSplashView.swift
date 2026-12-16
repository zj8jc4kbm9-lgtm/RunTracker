import SwiftUI
import UIKit

struct LaunchSplashView: View {
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false
    @State private var climbed = false
    @State private var leaving = false
    @State private var firstBeat = false
    @State private var lastBeat = false

    private var mark: some View {
        Image("RunTrackerMark").resizable().scaledToFit()
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            mark
                .saturation(reduceMotion ? 1 : 0)
                .overlay {
                    if !reduceMotion {
                        mark.mask {
                            GeometryReader { proxy in
                                // Move a feathered edge up the trail, using the original pixels.
                                LinearGradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .white, location: 0.09),
                                    .init(color: .white, location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                                .offset(y: proxy.size.height * (climbed ? 0.22 : 0.66))
                            }
                        }
                    }
                }
                .frame(maxWidth: 450)
                .scaleEffect(reduceMotion ? 1 : (leaving ? 1.035 : (entered ? 1 : 0.90)))
                .opacity(entered || reduceMotion ? 1 : 0)
        }
        .opacity(leaving ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.45), trigger: firstBeat)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.65), trigger: lastBeat)
        .task {
            do {
                if reduceMotion {
                    try await Task.sleep(for: .milliseconds(300))
                } else {
                    withAnimation(.timingCurve(0.20, 0.65, 0.25, 1, duration: 0.78)) { entered = true }
                    try await Task.sleep(for: .milliseconds(260))
                    withAnimation(.easeInOut(duration: 1.28)) { climbed = true }
                    try await Task.sleep(for: .milliseconds(170))
                    if UIApplication.shared.applicationState == .active { firstBeat = true }
                    try await Task.sleep(for: .milliseconds(940))
                    if UIApplication.shared.applicationState == .active { lastBeat = true }
                    try await Task.sleep(for: .milliseconds(290))
                }
                let fade = reduceMotion ? 180 : 420
                withAnimation(.easeInOut(duration: Double(fade) / 1000)) { leaving = true }
                try await Task.sleep(for: .milliseconds(fade))
                onFinish()
            } catch { return }
        }
    }
}

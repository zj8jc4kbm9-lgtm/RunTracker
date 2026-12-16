import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var routeProgress: CGFloat = 0
    @State private var logoScale: CGFloat = 0.94
    @State private var logoOpacity = 0.0
    @State private var overlayOpacity = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Reveal the original trail from the foreground to the summit.
            // Both layers use exactly the same artwork and aspect ratio.
            Image("RunTrackerMark")
                .resizable()
                .scaledToFit()
                .saturation(0)
                .overlay {
                    Image("RunTrackerMark")
                        .resizable()
                        .scaledToFit()
                        .mask {
                            LinearGradient(colors: [.clear, .white],
                                           startPoint: UnitPoint(x: 0.5, y: 0.66 - routeProgress * 0.40),
                                           endPoint: UnitPoint(x: 0.5, y: 0.71 - routeProgress * 0.40))
                        }
                }
                .frame(maxWidth: 450)
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
        }
        .opacity(overlayOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .task {
            do {
                if reduceMotion {
                    logoScale = 1
                    logoOpacity = 1
                    routeProgress = 1
                    try await Task.sleep(for: .milliseconds(350))
                } else {
                    withAnimation(.easeOut(duration: 0.45)) {
                        logoScale = 1
                        logoOpacity = 1
                    }
                    try await Task.sleep(for: .milliseconds(160))
                    withAnimation(.easeInOut(duration: 1.15)) { routeProgress = 1 }
                    try await Task.sleep(for: .milliseconds(1340))
                }
                withAnimation(.easeOut(duration: 0.24)) { overlayOpacity = 0 }
                try await Task.sleep(for: .milliseconds(250))
                onFinish()
            } catch { return }
        }
    }
}

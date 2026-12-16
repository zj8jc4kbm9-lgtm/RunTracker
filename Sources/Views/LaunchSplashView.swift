import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var logoScale: CGFloat = 0.82
    @State private var logoOpacity = 0.0
    @State private var glow = 0.12
    @State private var overlayOpacity = 1.0

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            Circle()
                .fill(Color.runAccent.opacity(glow * 0.16))
                .frame(width: 330, height: 330)
                .blur(radius: 92)

            Image("RunTrackerMark")
                .resizable()
                .scaledToFit()
                .frame(width: 340, height: 340)
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
                .shadow(color: Color.runAccent.opacity(glow * 0.24), radius: 30)
        }
        .opacity(overlayOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .task {
            if reduceMotion {
                logoScale = 1
                logoOpacity = 1
                glow = 1
                try? await Task.sleep(for: .milliseconds(650))
            } else {
                withAnimation(.spring(response: 0.78, dampingFraction: 0.76)) {
                    logoScale = 1
                    logoOpacity = 1
                }
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    glow = 0.9
                }
                try? await Task.sleep(for: .milliseconds(2150))
            }

            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.32)) {
                overlayOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }
            onFinish()
        }
    }
}

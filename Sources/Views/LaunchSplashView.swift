import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var runnerScale: CGFloat = 0.72
    @State private var runnerOpacity = 0.0
    @State private var titleOpacity = 0.0
    @State private var glow = 0.18
    @State private var overlayOpacity = 1.0

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.025, green: 0.035, blue: 0.025), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color.runAccent.opacity(glow * 0.16))
                .frame(width: 300, height: 300)
                .blur(radius: 70)

            Circle()
                .stroke(Color.runAccent.opacity(0.10), lineWidth: 1)
                .frame(width: 270, height: 270)
            Circle()
                .stroke(Color.runAccent.opacity(0.06), lineWidth: 1)
                .frame(width: 330, height: 330)

            VStack(spacing: 22) {
                Image("RunTrackerMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 248, height: 248)
                    .scaleEffect(runnerScale)
                    .opacity(runnerOpacity)
                    .shadow(color: Color.runAccent.opacity(0.12), radius: 22)
                    .frame(height: 250)

                VStack(spacing: 9) {
                    Text("RUNTRACKER")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                        .tracking(5)
                        .foregroundStyle(.white)

                    Text("RUN YOUR OWN LINE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(3.5)
                        .foregroundStyle(Color.runAccent)
                }
                .opacity(titleOpacity)
            }
        }
        .opacity(overlayOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .task {
            if reduceMotion {
                runnerScale = 1
                runnerOpacity = 1
                titleOpacity = 1
                try? await Task.sleep(for: .milliseconds(650))
            } else {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.62).delay(0.62)) {
                    runnerScale = 1
                    runnerOpacity = 1
                }
                withAnimation(.easeOut(duration: 0.55).delay(1.05)) {
                    titleOpacity = 1
                }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                    glow = 1
                }
                try? await Task.sleep(for: .milliseconds(2350))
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


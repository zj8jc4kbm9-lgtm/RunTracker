import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var routeProgress: CGFloat = 0
    @State private var logoScale: CGFloat = 0.88
    @State private var logoOpacity = 0.0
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
                .fill(Color.runAccent.opacity(glow * 0.17))
                .frame(width: 310, height: 310)
                .blur(radius: 78)

            Circle()
                .stroke(Color.runAccent.opacity(0.09), lineWidth: 1)
                .frame(width: 280, height: 280)
            Circle()
                .stroke(Color.runAccent.opacity(0.045), lineWidth: 1)
                .frame(width: 350, height: 350)

            VStack(spacing: 20) {
                ZStack {
                    Image("RunTrackerMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 248, height: 248)

                    // The route inside the R is traced on at launch, climbing
                    // from the lower trail toward the mountain summit.
                    MountainRouteTrace()
                        .trim(from: 0, to: routeProgress)
                        .stroke(
                            Color.white.opacity(0.92),
                            style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                        )
                        .blur(radius: 3)
                        .blendMode(.screen)
                        .frame(width: 248, height: 248)

                    MountainRouteTrace()
                        .trim(from: 0, to: routeProgress)
                        .stroke(
                            Color.runAccent,
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                        .frame(width: 248, height: 248)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                        .shadow(color: Color.runAccent, radius: 8)
                        .opacity(routeProgress > 0.98 ? 1 : 0)
                        .offset(x: 55, y: -48)
                }
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
                .shadow(color: Color.runAccent.opacity(0.13), radius: 24)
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
                logoScale = 1
                logoOpacity = 1
                routeProgress = 1
                titleOpacity = 1
                try? await Task.sleep(for: .milliseconds(650))
            } else {
                withAnimation(.spring(response: 0.72, dampingFraction: 0.78)) {
                    logoScale = 1
                    logoOpacity = 1
                }
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 1.35)) {
                    routeProgress = 1
                }
                withAnimation(.easeOut(duration: 0.55).delay(0.75)) {
                    titleOpacity = 1
                }
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    glow = 1
                }
                try? await Task.sleep(for: .milliseconds(2450))
            }

            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.34)) {
                overlayOpacity = 0
            }
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled else { return }
            onFinish()
        }
    }
}

private struct MountainRouteTrace: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.width * 0.2266, y: rect.height * 0.7910))
        path.addCurve(
            to: CGPoint(x: rect.width * 0.3887, y: rect.height * 0.6348),
            control1: CGPoint(x: rect.width * 0.3291, y: rect.height * 0.7471),
            control2: CGPoint(x: rect.width * 0.3662, y: rect.height * 0.6982)
        )
        path.addCurve(
            to: CGPoint(x: rect.width * 0.5625, y: rect.height * 0.5078),
            control1: CGPoint(x: rect.width * 0.4150, y: rect.height * 0.5566),
            control2: CGPoint(x: rect.width * 0.4980, y: rect.height * 0.5518)
        )
        path.addCurve(
            to: CGPoint(x: rect.width * 0.6563, y: rect.height * 0.3809),
            control1: CGPoint(x: rect.width * 0.6201, y: rect.height * 0.4678),
            control2: CGPoint(x: rect.width * 0.6494, y: rect.height * 0.4277)
        )
        path.addCurve(
            to: CGPoint(x: rect.width * 0.7246, y: rect.height * 0.2979),
            control1: CGPoint(x: rect.width * 0.6621, y: rect.height * 0.3418),
            control2: CGPoint(x: rect.width * 0.6836, y: rect.height * 0.3174)
        )
        return path
    }
}

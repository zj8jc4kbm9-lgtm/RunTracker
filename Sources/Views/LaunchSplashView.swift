import SwiftUI

struct LaunchSplashView: View {
    let onFinish: () -> Void

    @Environment(\\.accessibilityReduceMotion) private var reduceMotion
    @State private var routeProgress: CGFloat = 0
    @State private var logoScale: CGFloat = 0.94
    @State private var logoOpacity = 0.0
    @State private var glowOpacity = 0.35
    @State private var overlayOpacity = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Image("RunTrackerMark")
                .resizable()
                .scaledToFit()
                .frame(width: 286, height: 286)
                .overlay {
                    MountainRouteTrace()
                        .trim(from: 0, to: routeProgress)
                        .stroke(
                            Color.runAccent.opacity(0.34),
                            style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round)
                        )
                        .blur(radius: 9)
                        .frame(width: 286, height: 286)

                    MountainRouteTrace()
                        .trim(from: 0, to: routeProgress)
                        .stroke(
                            Color.runAccent,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                        .shadow(color: Color.runAccent.opacity(glowOpacity), radius: 8)
                        .frame(width: 286, height: 286)
                }
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
                .shadow(color: Color.runAccent.opacity(0.12), radius: 26)
        }
        .opacity(overlayOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RunTracker")
        .task {
            if reduceMotion {
                logoScale = 1
                logoOpacity = 1
                routeProgress = 1
                try? await Task.sleep(for: .milliseconds(500))
            } else {
                withAnimation(.easeOut(duration: 0.55)) {
                    logoScale = 1
                    logoOpacity = 1
                }
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 1.65)) {
                    routeProgress = 1
                }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    glowOpacity = 0.9
                }
                try? await Task.sleep(for: .milliseconds(2050))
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

import CoreHaptics
import UIKit

@MainActor
final class LaunchHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    // Prepare asynchronously during the logo fade. A slow engine must never
    // delay launch or play a late pattern after the splash has gone away.
    private var ready = false
    private var requestedAt: TimeInterval?

    func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return }
        self.engine = engine
        engine.playsHapticsOnly = true
        engine.start { [weak self, weak engine] error in
            Task { @MainActor in
                guard let self, let engine, engine === self.engine else { return }
                if error != nil { self.stop(); return }
                self.ready = true
                self.playIfReady()
            }
        }
    }

    func play() {
        guard UIApplication.shared.applicationState == .active else { return }
        guard engine != nil else {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            return
        }
        requestedAt = ProcessInfo.processInfo.systemUptime
        playIfReady()
    }

    private func playIfReady() {
        guard ready, let engine, let requestedAt,
              ProcessInfo.processInfo.systemUptime - requestedAt < 0.2,
              UIApplication.shared.applicationState == .active else { return }
        self.requestedAt = nil
        let rumble = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.32)
        ], relativeTime: 0, duration: 1.18)

        let envelope = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.25),
            .init(relativeTime: 0.12, value: 0.78),
            .init(relativeTime: 0.45, value: 0.88),
            .init(relativeTime: 0.66, value: 0.70),
            .init(relativeTime: 0.98, value: 1),
            .init(relativeTime: 1.08, value: 0.95),
            .init(relativeTime: 1.18, value: 0)
        ], relativeTime: 0)
        do {
            let pattern = try CHHapticPattern(events: [rumble], parameterCurves: [envelope])
            player = try engine.makePlayer(with: pattern)
            try player?.start(atTime: CHHapticTimeImmediate)
        } catch {
            stop()
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }

    func stop() {
        requestedAt = nil
        ready = false
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        engine?.stop(completionHandler: nil)
        engine = nil
    }
}

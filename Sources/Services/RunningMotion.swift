import Foundation
import CoreMotion

@MainActor
final class RunningMotion {
    private let motion = CMMotionManager()
    private let steps = CMPedometer()
    private var generation = UUID()
    private(set) var evidence = MotionEvidence()

    func stop() {
        generation = UUID()
        steps.stopUpdates()
        motion.stopDeviceMotionUpdates()
        evidence = MotionEvidence()
    }

    func start() {
        stop()
        guard CMPedometer.authorizationStatus() == .authorized else { return }
        let current = generation
        steps.startUpdates(from: Date()) { [weak self] data, _ in
            guard let data else { return }
            let cadence = data.currentCadence?.doubleValue
            let pace = data.currentPace?.doubleValue
            let time = data.endDate
            Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.evidence.cadenceTime = time
                self.evidence.cadence = cadence
                self.evidence.speedHint = pace.flatMap { $0 > 0 ? 1 / $0 : nil }
            }
        }
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
            guard let sample else { return }
            let a = sample.userAcceleration, r = sample.rotationRate
            let acceleration = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            let rotation = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
            let age = ProcessInfo.processInfo.systemUptime - sample.timestamp
            guard abs(age) <= 0.5 else { return }
            let time = Date().addingTimeInterval(-age)
            Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.evidence.observe(acceleration: acceleration, rotation: rotation, at: time)
            }
        }
    }
}

import Foundation
import Network
import Combine

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var isConnected = true
    @Published private(set) var isExpensive = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.runtracker.network-monitor")
    private var pendingUpdate: Task<Void, Never>?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive

            Task { @MainActor [weak self] in
                self?.scheduleUpdate(connected: connected, expensive: expensive)
            }
        }
        monitor.start(queue: queue)
    }

    private func scheduleUpdate(connected: Bool, expensive: Bool) {
        pendingUpdate?.cancel()
        pendingUpdate = Task {
            // Small debounce prevents the map from flickering during brief network changes.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            isConnected = connected
            isExpensive = expensive
        }
    }

    deinit {
        monitor.cancel()
        pendingUpdate?.cancel()
    }
}

import Foundation
import Network
import Observation

/// Lightweight connectivity signal for offline library filtering and radio fallback.
@Observable
@MainActor
final class NetworkReachability {
    private(set) var isOnline = true

    /// Fired when `isOnline` flips (not on redundant same-status updates).
    @ObservationIgnored
    var onConnectivityChange: ((Bool) -> Void)?

    @ObservationIgnored
    private let monitor = NWPathMonitor()
    @ObservationIgnored
    private let queue = DispatchQueue(label: "com.gomusic.network-reachability")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let online = path.status == .satisfied
                guard self.isOnline != online else { return }
                self.isOnline = online
                self.onConnectivityChange?(online)
            }
        }
        monitor.start(queue: queue)
        // Seed ASAP so radio doesn't wait on the first async callback.
        let initialOnline = monitor.currentPath.status == .satisfied
        isOnline = initialOnline
    }

    deinit {
        monitor.cancel()
    }
}

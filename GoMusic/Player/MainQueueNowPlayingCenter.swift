import MediaPlayer
import UIKit

/// MPNowPlayingInfoCenter — только GCD main queue. Swift @MainActor ≠ libdispatch main.
final class MainQueueNowPlayingCenter: @unchecked Sendable {
    private struct UncheckedSendableBox<Value>: @unchecked Sendable {
        let value: Value
    }

    func setNowPlayingInfo(_ info: [String: Any]) {
        let payload = UncheckedSendableBox(value: info)
        onMainQueue {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = payload.value
        }
    }

    func setArtwork(_ image: UIImage) {
        let payload = UncheckedSendableBox(value: image)
        onMainQueue {
            let artwork = MPMediaItemArtwork(boundsSize: payload.value.size) { _ in payload.value }
            guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    func setPlaybackRate(isPlaying: Bool, elapsed: TimeInterval) {
        let rate = isPlaying ? 1.0 : 0.0
        onMainQueue {
            guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
            info[MPNowPlayingInfoPropertyPlaybackRate] = rate
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    func clear() {
        onMainQueue {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    private func onMainQueue(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}

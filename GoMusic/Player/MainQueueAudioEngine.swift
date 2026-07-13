import AVFoundation
import Foundation

/// AVPlayer — только GCD main queue. Swift @MainActor ≠ libdispatch main.
final class MainQueueAudioEngine: @unchecked Sendable {
    private final class State: @unchecked Sendable {
        var player: AVPlayer?
        var endObserver: NSObjectProtocol?
        var timeObserver: Any?
        var activeGeneration = 0
        var playbackStartedAt: Date?
        var resourceLoader: AuthenticatedStreamResourceLoader?
        /// Держим asset, пока играет item — иначе ResourceLoader может быть освобождён.
        var currentAsset: AVURLAsset?
    }

    private let state = State()
    private let minimumPlaybackBeforeEnd: TimeInterval = 3

    func play(
        url: URL,
        resourceLoader: AuthenticatedStreamResourceLoader? = nil,
        generation: Int,
        onEnd: @escaping @Sendable () -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.startItem(
                    url: url,
                    resourceLoader: resourceLoader,
                    generation: generation,
                    seekTo: nil,
                    onEnd: onEnd
                )
                self.ensurePlayer().play()
                PlayerDebugLog.log("AVPlayer.play url=\(url.lastPathComponent) gen=\(generation)", category: "Player")
                continuation.resume()
            }
        }
    }

    func switchToURL(
        _ url: URL,
        at seconds: TimeInterval,
        generation: Int,
        onEnd: @escaping @Sendable () -> Void
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.startItem(
                    url: url,
                    resourceLoader: nil,
                    generation: generation,
                    seekTo: seconds,
                    onEnd: onEnd
                ) { player in
                    player.play()
                    PlayerDebugLog.log(
                        "AVPlayer switched to file \(url.lastPathComponent) @ \(Int(seconds))s gen=\(generation)",
                        category: "Player"
                    )
                    continuation.resume()
                }
            }
        }
    }

    func play() {
        DispatchQueue.main.async { self.ensurePlayer().play() }
    }

    func pause() {
        DispatchQueue.main.async { self.ensurePlayer().pause() }
    }

    func setPeriodicTimeObserver(
        interval: TimeInterval = 0.5,
        handler: @escaping @Sendable (TimeInterval) -> Void
    ) {
        DispatchQueue.main.async {
            self.removeTimeObserver()
            let player = self.ensurePlayer()
            let cmInterval = CMTime(seconds: interval, preferredTimescale: 600)
            self.state.timeObserver = player.addPeriodicTimeObserver(
                forInterval: cmInterval,
                queue: .main
            ) { time in
                let seconds = CMTimeGetSeconds(time)
                guard seconds.isFinite, seconds >= 0 else { return }
                handler(seconds)
            }
        }
    }

    func removePeriodicTimeObserver() {
        DispatchQueue.main.async {
            self.removeTimeObserver()
        }
    }

    func isPlaying() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let rate = self.state.player?.rate ?? 0
                continuation.resume(returning: rate > 0)
            }
        }
    }

    func currentTime() async -> TimeInterval {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let seconds = CMTimeGetSeconds(self.state.player?.currentTime() ?? .zero)
                continuation.resume(returning: seconds.isFinite ? max(0, seconds) : 0)
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        DispatchQueue.main.async { self.ensurePlayer().seek(to: time) }
    }

    func stop() {
        DispatchQueue.main.async {
            self.removeEndObserver()
            self.removeTimeObserver()
            self.state.resourceLoader?.cancelAll()
            self.state.resourceLoader = nil
            self.state.currentAsset = nil
            self.state.activeGeneration = 0
            self.state.playbackStartedAt = nil
            self.state.player?.pause()
            self.state.player?.replaceCurrentItem(with: nil)
        }
    }

    // MARK: - Private

    private func startItem(
        url: URL,
        resourceLoader: AuthenticatedStreamResourceLoader?,
        generation: Int,
        seekTo seconds: TimeInterval?,
        onEnd: @escaping @Sendable () -> Void,
        completion: ((AVPlayer) -> Void)? = nil
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        removeEndObserver()
        state.resourceLoader?.cancelAll()
        state.activeGeneration = generation
        state.playbackStartedAt = Date()

        let player = ensurePlayer()
        let item = makePlayerItem(url: url, resourceLoader: resourceLoader)
        installEndObserver(for: item, generation: generation, onEnd: onEnd)
        player.replaceCurrentItem(with: item)

        if let seconds {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                completion?(player)
            }
        } else {
            completion?(player)
        }
    }

    private func makePlayerItem(
        url: URL,
        resourceLoader: AuthenticatedStreamResourceLoader?
    ) -> AVPlayerItem {
        if let resourceLoader, !url.isFileURL {
            let asset = AVURLAsset(url: url)
            asset.resourceLoader.setDelegate(resourceLoader, queue: DispatchQueue(label: "com.gomusic.asset-loader"))
            state.resourceLoader = resourceLoader
            state.currentAsset = asset
            let item = AVPlayerItem(asset: asset)
            configure(item)
            return item
        }

        state.resourceLoader = nil
        state.currentAsset = nil
        let item = AVPlayerItem(url: url)
        configure(item)
        return item
    }

    private func configure(_ item: AVPlayerItem) {
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        item.preferredForwardBufferDuration = 60
    }

    private func installEndObserver(
        for item: AVPlayerItem,
        generation: Int,
        onEnd: @escaping @Sendable () -> Void
    ) {
        state.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            guard generation == self.state.activeGeneration else { return }
            guard let started = self.state.playbackStartedAt,
                  Date().timeIntervalSince(started) >= self.minimumPlaybackBeforeEnd else {
                PlayerDebugLog.warn("ignoring spurious end event gen=\(generation)", category: "Player")
                return
            }
            PlayerDebugLog.log("track finished gen=\(generation)", category: "Player")
            DispatchQueue.main.async {
                onEnd()
            }
        }
    }

    private func removeTimeObserver() {
        if let timeObserver = state.timeObserver, let player = state.player {
            player.removeTimeObserver(timeObserver)
            state.timeObserver = nil
        }
    }

    private func removeEndObserver() {
        if let endObserver = state.endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            state.endObserver = nil
        }
    }

    @discardableResult
    private func ensurePlayer() -> AVPlayer {
        dispatchPrecondition(condition: .onQueue(.main))
        if let player = state.player { return player }
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = false
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        state.player = player
        return player
    }
}

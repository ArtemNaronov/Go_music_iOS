import AVFoundation
import Foundation

/// AVPlayer — только GCD main queue. Swift @MainActor ≠ libdispatch main.
final class MainQueueAudioEngine: @unchecked Sendable {
    private final class State: @unchecked Sendable {
        var player: AVPlayer?
        var endObserver: NSObjectProtocol?
        var failureObserver: NSObjectProtocol?
        var timeObserver: Any?
        var timeControlObserver: NSKeyValueObservation?
        var stallWorkItem: DispatchWorkItem?
        var activeGeneration = 0
        var playbackStartedAt: Date?
        var resourceLoader: AuthenticatedStreamResourceLoader?
        /// Держим asset, пока играет item — иначе ResourceLoader может быть освобождён.
        var currentAsset: AVURLAsset?
        var isNetworkItem = false
        var onFailure: (@Sendable () -> Void)?
        var onStall: (@Sendable () -> Void)?
    }

    private let state = State()
    private let minimumPlaybackBeforeEnd: TimeInterval = 3
    private let stallTimeout: TimeInterval = 8

    func play(
        url: URL,
        resourceLoader: AuthenticatedStreamResourceLoader? = nil,
        generation: Int,
        onEnd: @escaping @Sendable () -> Void,
        onFailure: (@Sendable () -> Void)? = nil,
        onStall: (@Sendable () -> Void)? = nil
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.startItem(
                    url: url,
                    resourceLoader: resourceLoader,
                    generation: generation,
                    seekTo: nil,
                    onEnd: onEnd,
                    onFailure: onFailure,
                    onStall: onStall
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
        onEnd: @escaping @Sendable () -> Void,
        onFailure: (@Sendable () -> Void)? = nil,
        onStall: (@Sendable () -> Void)? = nil
    ) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.startItem(
                    url: url,
                    resourceLoader: nil,
                    generation: generation,
                    seekTo: seconds,
                    onEnd: onEnd,
                    onFailure: onFailure,
                    onStall: onStall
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
            self.removeFailureObserver()
            self.removeStallObserver()
            self.removeTimeObserver()
            self.state.resourceLoader?.cancelAll()
            self.state.resourceLoader = nil
            self.state.currentAsset = nil
            self.state.activeGeneration = 0
            self.state.playbackStartedAt = nil
            self.state.onFailure = nil
            self.state.onStall = nil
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
        onFailure: (@Sendable () -> Void)?,
        onStall: (@Sendable () -> Void)?,
        completion: ((AVPlayer) -> Void)? = nil
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        removeEndObserver()
        removeFailureObserver()
        cancelStallTimeout()
        state.resourceLoader?.cancelAll()
        state.activeGeneration = generation
        state.playbackStartedAt = Date()
        state.onFailure = onFailure
        state.onStall = onStall
        state.isNetworkItem = !url.isFileURL

        let player = ensurePlayer()
        let item = makePlayerItem(url: url, resourceLoader: resourceLoader)
        installEndObserver(for: item, generation: generation, onEnd: onEnd)
        installFailureObserver(for: item, generation: generation)
        installStallObserver(on: player, generation: generation)
        player.replaceCurrentItem(with: item)

        if let seconds {
            seekWhenReady(item: item, player: player, seconds: seconds) {
                completion?(player)
            }
        } else {
            completion?(player)
        }
    }

    /// Seek only after the new item is ready — seeking immediately after replaceCurrentItem
    /// often lands early/zero and sounds like a multi-second rewind.
    private func seekWhenReady(
        item: AVPlayerItem,
        player: AVPlayer,
        seconds: TimeInterval,
        completion: @escaping () -> Void
    ) {
        dispatchPrecondition(condition: .onQueue(.main))

        var didFinish = false
        var observation: NSKeyValueObservation?

        let finishSeek = { [weak player] in
            guard !didFinish else { return }
            didFinish = true
            observation?.invalidate()
            observation = nil

            guard let player else {
                completion()
                return
            }
            let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
            // Slight tolerance avoids decoder keyframe snap that feels like a jump-back.
            let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
            player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance) { _ in
                completion()
            }
        }

        if item.status == .readyToPlay {
            finishSeek()
            return
        }

        observation = item.observe(\.status, options: [.new]) { observed, _ in
            switch observed.status {
            case .readyToPlay, .failed:
                DispatchQueue.main.async(execute: finishSeek)
            default:
                break
            }
        }

        // Safety: don't hang forever if status never flips.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: finishSeek)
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
        // Balance: fast enough start, enough headroom to avoid underrun glitches on Wi‑Fi blips.
        item.preferredForwardBufferDuration = 8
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

    private func installFailureObserver(for item: AVPlayerItem, generation: Int) {
        state.failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            guard generation == self.state.activeGeneration else { return }
            PlayerDebugLog.warn("AVPlayerItem failed gen=\(generation)", category: "Player")
            self.cancelStallTimeout()
            let handler = self.state.onFailure
            DispatchQueue.main.async {
                handler?()
            }
        }
    }

    private func installStallObserver(on player: AVPlayer, generation: Int) {
        state.timeControlObserver?.invalidate()
        state.timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard let self else { return }
            guard generation == self.state.activeGeneration else { return }
            guard self.state.isNetworkItem else {
                self.cancelStallTimeout()
                return
            }

            if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                self.scheduleStallTimeout(generation: generation)
            } else {
                self.cancelStallTimeout()
            }
        }
    }

    private func scheduleStallTimeout(generation: Int) {
        cancelStallTimeout()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard generation == self.state.activeGeneration else { return }
            guard self.state.isNetworkItem else { return }
            guard self.state.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            PlayerDebugLog.warn("AVPlayer stalled gen=\(generation)", category: "Player")
            let handler = self.state.onStall
            handler?()
        }
        state.stallWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + stallTimeout, execute: work)
    }

    private func cancelStallTimeout() {
        state.stallWorkItem?.cancel()
        state.stallWorkItem = nil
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

    private func removeFailureObserver() {
        if let failureObserver = state.failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            state.failureObserver = nil
        }
    }

    private func removeStallObserver() {
        cancelStallTimeout()
        state.timeControlObserver?.invalidate()
        state.timeControlObserver = nil
    }

    @discardableResult
    private func ensurePlayer() -> AVPlayer {
        dispatchPrecondition(condition: .onQueue(.main))
        if let player = state.player { return player }
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = true
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        state.player = player
        return player
    }
}

import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
final class PlayerService {
    let state: PlayerState
    let chrome = PlayerChromeState()

    private let streamCache: StreamCacheService
    private let imageLoader: ImageLoader
    private let apiClient: APIClient
    private let musicRepository: MusicRepository
    private let engine = MainQueueAudioEngine()
    private let nowPlayingCenter = MainQueueNowPlayingCenter()
    private var unshuffledQueue: [Track] = []
    private var playbackTask: Task<Void, Never>?
    private var coverTask: Task<Void, Never>?
    private var radioRefillTask: Task<Void, Never>?
    private var cacheTask: Task<Void, Never>?
    private var radioPlayedIDs: [String] = []
    private var radioSession: RadioSession?
    private var playbackGeneration = 0
    private var isAppInForeground = true
    private var wasInBackground = false
    private var isUsingNetworkStream = false
    private var lastNowPlayingElapsedUpdate: TimeInterval = -1

    private enum Radio {
        static let batchLimit = 20
        static let prefetchThreshold = 2
    }

    private struct RadioSession: Equatable {
        enum Mode: Equatable {
            case library
            case station(String)
            case artist(String)
            case seed(String)
        }

        let mode: Mode
        let title: String
    }

    init(
        streamCache: StreamCacheService,
        imageLoader: ImageLoader,
        apiClient: APIClient,
        musicRepository: MusicRepository
    ) {
        self.state = PlayerState()
        self.streamCache = streamCache
        self.imageLoader = imageLoader
        self.apiClient = apiClient
        self.musicRepository = musicRepository
        PlayerDebugLog.log("PlayerService init")
        DispatchQueue.main.async {
            Task { @MainActor in
                await self.activateAudioSession()
                self.registerAudioSessionInterruptionObserver()
                UIApplication.shared.beginReceivingRemoteControlEvents()
                self.configureRemoteCommands()
            }
        }
    }

    func play(tracks: [Track], startAt index: Int = 0, shuffled: Bool = false) {
        guard !tracks.isEmpty else { return }
        state.setRadioMode(false)
        radioPlayedIDs = []
        radioSession = nil
        PlayerDebugLog.log("play track='\(tracks[index].title)' id=\(tracks[index].id.prefix(8))…")
        playPreparedQueue(tracks: tracks, startAt: index, shuffled: shuffled)
    }

    func play(track: Track, in tracks: [Track]? = nil) {
        if let tracks, let index = tracks.firstIndex(of: track) {
            play(tracks: tracks, startAt: index, shuffled: state.isShuffled)
        } else {
            play(tracks: [track], startAt: 0, shuffled: false)
        }
    }

    func acknowledgeNowPlayingPresentation() {
        dismissNowPlaying()
    }

    func presentNowPlaying() {
        chrome.isNowPlayingPresented = true
    }

    func dismissNowPlaying() {
        chrome.isNowPlayingPresented = false
    }

    func togglePlayPause() {
        if state.isPlaying {
            engine.pause()
            state.setIsPlaying(false)
        } else {
            engine.play()
            state.setIsPlaying(true)
        }
        refreshNowPlayingPlaybackState()
    }

    func next() {
        guard !state.queue.isEmpty else { return }
        PlayerDebugLog.log("next()")

        if let currentIndex = state.currentIndex {
            if currentIndex + 1 < state.queue.count {
                state.setCurrentIndex(currentIndex + 1)
            } else if state.repeatMode == .all {
                state.setCurrentIndex(0)
            } else if state.isRadioMode {
                refillRadioAndAdvance()
                return
            } else {
                return
            }
        } else {
            state.setCurrentIndex(0)
        }

        cancelTrackTasks()
        startPlaybackTask()
        prefetchRadioIfNeeded()
    }

    func previous() {
        guard !state.queue.isEmpty else { return }
        PlayerDebugLog.log("previous()")

        if state.currentTime > 3 {
            engine.seek(to: 0)
            state.setCurrentTime(0)
            refreshNowPlayingElapsedTime(0)
            return
        }

        if let currentIndex = state.currentIndex {
            if currentIndex > 0 {
                state.setCurrentIndex(currentIndex - 1)
            } else if state.repeatMode == .all {
                state.setCurrentIndex(state.queue.count - 1)
            } else {
                return
            }
        } else {
            state.setCurrentIndex(0)
        }

        cancelTrackTasks()
        startPlaybackTask()
    }

    func seek(to time: TimeInterval) {
        let clamped = min(max(time, 0), safeDuration)
        engine.seek(to: clamped)
        state.setCurrentTime(clamped)
        refreshNowPlayingElapsedTime(clamped)
    }

    func toggleShuffle() {
        guard let currentTrack = state.currentTrack else {
            state.setIsShuffled(!state.isShuffled)
            return
        }

        state.setIsShuffled(!state.isShuffled)
        if state.isShuffled {
            unshuffledQueue = state.queue
            state.setQueue(state.queue.shuffled())
        } else {
            state.setQueue(unshuffledQueue)
        }

        state.setCurrentIndex(state.queue.firstIndex(of: currentTrack) ?? 0)
    }

    func toggleRepeat() {
        var mode = state.repeatMode
        mode.toggle()
        state.setRepeatMode(mode)
    }

    func startRadio() async {
        await startRadio(session: RadioSession(mode: .library, title: "Go Radio"))
    }

    func startStationRadio(stationID: String, title: String) async {
        await startRadio(session: RadioSession(mode: .station(stationID), title: title))
    }

    func startArtistRadio(artistID: String, title: String) async {
        await startRadio(session: RadioSession(mode: .artist(artistID), title: title))
    }

    func startSimilarRadio(seedTrackID: String, title: String) async {
        await startRadio(session: RadioSession(mode: .seed(seedTrackID), title: title))
    }

    private func startRadio(session: RadioSession) async {
        if state.isRadioMode,
           radioSession == session,
           state.hasQueue {
            togglePlayPause()
            return
        }

        radioRefillTask?.cancel()
        cancelTrackTasks()
        radioSession = session
        await beginRadio()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isAppInForeground = true
            guard wasInBackground, state.currentTrack != nil else { return }
            wasInBackground = false
            Task { await syncPlaybackAfterForeground() }
        case .inactive:
            break
        case .background:
            isAppInForeground = false
            wasInBackground = true
            engine.removePeriodicTimeObserver()
            Task { await keepPlaybackAliveInBackground() }
        @unknown default:
            break
        }
    }

    // MARK: - Private

    private var safeDuration: TimeInterval {
        state.duration.isFinite && state.duration > 0 ? state.duration : 1
    }

    private func startPlaybackTask() {
        playbackTask = Task { @MainActor [weak self] in
            await self?.startCurrentTrack()
        }
    }

    private func registerAudioSessionInterruptionObserver() {
        let session = AVAudioSession.sharedInstance()
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                self?.handleAudioSessionInterruption(
                    typeValue: typeValue,
                    optionsValue: optionsValue
                )
            }
        }
    }

    private func handleAudioSessionInterruption(typeValue: UInt?, optionsValue: UInt?) {
        guard let typeValue,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            engine.pause()
            if state.isPlaying {
                state.setIsPlaying(false)
                refreshNowPlayingPlaybackState()
            }
        case .ended:
            guard let optionsValue else { return }
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume), state.currentTrack != nil {
                Task { @MainActor in
                    await self.activateAudioSession()
                    self.engine.play()
                    self.state.setIsPlaying(true)
                    self.refreshNowPlayingPlaybackState()
                }
            }
        @unknown default:
            break
        }
    }

    private func startCurrentTrack() async {
        playbackGeneration += 1
        let generation = playbackGeneration

        guard let track = state.currentTrack else {
            PlayerDebugLog.warn("startCurrentTrack: no currentTrack")
            return
        }

        PlayerDebugLog.log("startCurrentTrack gen=\(generation) track='\(track.title)'")
        state.beginTrackLoad(for: track)
        recordRadioPlay(track)

        do {
            await activateAudioSession()

            let playbackURL: URL
            if let cachedURL = await streamCache.cachedURL(for: track) {
                PlayerDebugLog.log("cache HIT — \(cachedURL.lastPathComponent)", category: "Player")
                playbackURL = cachedURL
                isUsingNetworkStream = false
            } else {
                // ?token= в URL — AVPlayer сам делает Range без Authorization-header проблем.
                playbackURL = try apiClient.streamURL(forTrackID: track.id)
                PlayerDebugLog.log("streaming token-URL \(playbackURL.lastPathComponent)", category: "Player")
                isUsingNetworkStream = true
            }

            guard !Task.isCancelled, generation == playbackGeneration else {
                PlayerDebugLog.warn("cancelled before play gen=\(generation)")
                return
            }

            await engine.play(
                url: playbackURL,
                generation: generation,
                onEnd: makeTrackEndHandler()
            )

            guard !Task.isCancelled, generation == playbackGeneration else { return }

            state.finishPlaybackStart()
            installPeriodicTimeObserver(generation: generation)
            PlayerDebugLog.log("playback started gen=\(generation)")
            publishNowPlayingMetadata(for: track)

            cacheTrackInBackgroundIfNeeded(track: track, generation: generation)

            coverTask?.cancel()
            if isAppInForeground {
                coverTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    await self?.loadCover(for: track, generation: generation)
                }
            }
        } catch is CancellationError {
            PlayerDebugLog.warn("CancellationError gen=\(generation)")
            if generation == playbackGeneration {
                state.setIsLoading(false)
            }
        } catch {
            PlayerDebugLog.error("playback failed: \(error.localizedDescription)")
            guard generation == playbackGeneration else { return }
            state.setIsLoading(false)
            state.setIsPlaying(false)
            state.setPlaybackError((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func cancelTrackTasks() {
        playbackTask?.cancel()
        coverTask?.cancel()
        cacheTask?.cancel()
        engine.removePeriodicTimeObserver()
    }

    private func cacheTrackInBackgroundIfNeeded(track: Track, generation: Int) {
        cacheTask?.cancel()
        cacheTask = Task(priority: .utility) { [streamCache, apiClient, weak self] in
            do {
                if await streamCache.cachedURL(for: track) != nil { return }

                let request = try apiClient.makeStreamRequest(for: track.id)
                guard !Task.isCancelled else { return }
                let cachedURL = try await streamCache.playbackURL(for: track, request: request)
                guard !Task.isCancelled else { return }
                PlayerDebugLog.log("background cache done gen=\(generation)", category: "Cache")
                await self?.swapToCachedPlaybackIfNeeded(
                    track: track,
                    cachedURL: cachedURL,
                    generation: generation
                )
            } catch is CancellationError {
                return
            } catch {
                PlayerDebugLog.warn("background cache failed: \(error.localizedDescription)", category: "Cache")
            }
        }
    }

    private func activateAudioSession() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                let session = AVAudioSession.sharedInstance()
                do {
                    try session.setCategory(.playback, mode: .default)
                    try session.setActive(true)
                    PlayerDebugLog.log("audio session active")
                } catch {
                    PlayerDebugLog.error("audio session failed: \(error.localizedDescription)")
                }
                continuation.resume()
            }
        }
    }

    private func publishNowPlayingMetadata(for track: Track) {
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistName ?? "Unknown Artist",
            MPMediaItemPropertyAlbumTitle: track.albumTitle ?? "",
            MPMediaItemPropertyPlaybackDuration: safeDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: state.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: state.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false
        ]

        nowPlayingCenter.setNowPlayingInfo(info)

        if let image = state.displayCoverImage {
            nowPlayingCenter.setArtwork(image)
        }
    }

    private func installPeriodicTimeObserver(generation: Int) {
        lastNowPlayingElapsedUpdate = -1
        engine.setPeriodicTimeObserver { [weak self] seconds in
            Task { @MainActor in
                guard let self, generation == self.playbackGeneration else { return }
                self.state.setCurrentTime(seconds)
                // Lock Screen: обновляем не чаще раза в секунду, чтобы не дёргать MPNowPlayingInfoCenter.
                if abs(seconds - self.lastNowPlayingElapsedUpdate) >= 1 || seconds < self.lastNowPlayingElapsedUpdate {
                    self.lastNowPlayingElapsedUpdate = seconds
                    self.refreshNowPlayingElapsedTime(seconds)
                }
            }
        }
    }

    private func keepPlaybackAliveInBackground() async {
        await activateAudioSession()
        await swapToCachedPlaybackIfNeeded()
        guard state.isPlaying else { return }
        engine.play()
        refreshNowPlayingPlaybackState()
        PlayerDebugLog.log("background — keeping playback alive", category: "Player")
    }

    private func swapToCachedPlaybackIfNeeded(
        track: Track? = nil,
        cachedURL: URL? = nil,
        generation: Int? = nil
    ) async {
        let activeGeneration = generation ?? playbackGeneration
        guard activeGeneration == playbackGeneration else { return }
        guard isUsingNetworkStream, state.isPlaying else { return }

        let currentTrack = track ?? state.currentTrack
        guard let currentTrack else { return }

        let fileURL: URL?
        if let cachedURL {
            fileURL = cachedURL
        } else {
            fileURL = await streamCache.cachedURL(for: currentTrack)
        }
        guard let fileURL, fileURL.isFileURL else { return }

        let position = await engine.currentTime()
        let onEnd = makeTrackEndHandler()

        await engine.switchToURL(
            fileURL,
            at: position,
            generation: activeGeneration,
            onEnd: onEnd
        )

        isUsingNetworkStream = false
        PlayerDebugLog.log("switched to cached file for background playback", category: "Player")
    }

    private func makeTrackEndHandler() -> @Sendable () -> Void {
        { [weak self] in
            Task { @MainActor in
                self?.handleTrackFinished()
            }
        }
    }

    private func syncPlaybackAfterForeground() async {
        await activateAudioSession()

        let actuallyPlaying = await engine.isPlaying()
        if state.currentTrack != nil {
            if actuallyPlaying {
                state.setIsPlaying(true)
            } else if state.isPlaying {
                engine.play()
            }
            installPeriodicTimeObserver(generation: playbackGeneration)
        }

        let time = await engine.currentTime()
        state.setCurrentTime(time)
        refreshNowPlayingElapsedTime(time)
        refreshNowPlayingPlaybackState()

        if let track = state.currentTrack,
           track.hasCover == true,
           state.displayCoverImage == nil {
            let generation = playbackGeneration
            coverTask = Task { @MainActor [weak self] in
                await self?.loadCover(for: track, generation: generation)
            }
        }

        PlayerDebugLog.log("foreground — synced playback", category: "Player")
    }

    private func refreshNowPlayingElapsedTime(_ time: TimeInterval) {
        nowPlayingCenter.setPlaybackRate(isPlaying: state.isPlaying, elapsed: time)
    }

    private func refreshNowPlayingPlaybackState() {
        nowPlayingCenter.setPlaybackRate(
            isPlaying: state.isPlaying,
            elapsed: state.currentTime
        )
    }

    private func loadCover(for track: Track, generation: Int) async {
        guard generation == playbackGeneration, track.hasCover == true else { return }

        let image = await imageLoader.image(forTrackID: track.id, maxPixelSize: 256)
        guard !Task.isCancelled, generation == playbackGeneration, let image else { return }

        state.applyCover(image, for: track.id)
        if isAppInForeground {
            nowPlayingCenter.setArtwork(image)
        }
        PlayerDebugLog.log("cover applied gen=\(generation)", category: "Player")
    }

    private func handleTrackFinished() {
        PlayerDebugLog.log("handleTrackFinished", category: "Player")
        if state.repeatMode == .one {
            engine.seek(to: 0)
            engine.play()
            state.setIsPlaying(true)
            refreshNowPlayingPlaybackState()
            return
        }
        next()
    }

    private func beginRadio() async {
        do {
            radioPlayedIDs = []
            let response = try await musicRepository.fetchRadio(query: currentRadioQuery())
            guard !Task.isCancelled else { return }
            guard !response.items.isEmpty else {
                state.setPlaybackError("Your library is empty.")
                return
            }

            PlayerDebugLog.log(
                "radio start — \(response.returned)/\(response.totalAvailable) tracks",
                category: "Player"
            )
            state.setPlaybackError(nil)
            let radioState = radioPresentation(for: radioSession ?? RadioSession(mode: .library, title: "Go Radio"))
            state.setRadioMode(
                true,
                title: radioState.title,
                kind: radioState.kind,
                contextID: radioState.contextID
            )
            playPreparedQueue(tracks: response.items, startAt: 0, shuffled: false)
        } catch is CancellationError {
            return
        } catch {
            state.setPlaybackError((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func playPreparedQueue(tracks: [Track], startAt index: Int, shuffled: Bool) {
        guard !tracks.isEmpty else { return }

        cancelTrackTasks()
        unshuffledQueue = tracks

        let preparedQueue = shuffled ? tracks.shuffled() : tracks
        let startIndex: Int
        if shuffled, index < tracks.count {
            let startTrack = tracks[index]
            startIndex = preparedQueue.firstIndex(of: startTrack) ?? 0
        } else {
            startIndex = min(max(index, 0), preparedQueue.count - 1)
        }

        state.configureQueue(preparedQueue, startAt: startIndex, shuffled: shuffled)
        startPlaybackTask()
        prefetchRadioIfNeeded()
    }

    private func refillRadioAndAdvance() {
        cancelTrackTasks()

        radioRefillTask = Task { @MainActor [weak self] in
            await self?.refillRadioQueueAndPlayNext()
        }
    }

    private func refillRadioQueueAndPlayNext() async {
        guard state.isRadioMode else { return }

        do {
            let newTracks = try await fetchMoreRadioTracks()
            guard !Task.isCancelled, state.isRadioMode else { return }
            guard appendRadioTracks(newTracks) else {
                state.setPlaybackError("Radio has played through your library.")
                return
            }

            if let currentIndex = state.currentIndex, currentIndex + 1 < state.queue.count {
                state.setCurrentIndex(currentIndex + 1)
            } else {
                return
            }

            PlayerDebugLog.log("radio refill — queue=\(state.queue.count)", category: "Player")
            startPlaybackTask()
            prefetchRadioIfNeeded()
        } catch is CancellationError {
            return
        } catch {
            PlayerDebugLog.warn("radio refill failed: \(error.localizedDescription)", category: "Player")
        }
    }

    private func prefetchRadioIfNeeded() {
        guard isAppInForeground else { return }
        guard state.isRadioMode, let currentIndex = state.currentIndex else { return }
        let remaining = state.queue.count - currentIndex - 1
        guard remaining <= Radio.prefetchThreshold else { return }

        radioRefillTask?.cancel()
        radioRefillTask = Task { @MainActor [weak self] in
            guard let self, self.state.isRadioMode else { return }
            do {
                let newTracks = try await self.fetchMoreRadioTracks()
                guard !Task.isCancelled, self.state.isRadioMode else { return }
                guard self.appendRadioTracks(newTracks) else { return }
                PlayerDebugLog.log("radio prefetch — queue=\(self.state.queue.count)", category: "Player")
            } catch {
                PlayerDebugLog.warn("radio prefetch failed: \(error.localizedDescription)", category: "Player")
            }
        }
    }

    private func fetchMoreRadioTracks() async throws -> [Track] {
        let response = try await musicRepository.fetchRadio(query: currentRadioQuery())
        return response.items
    }

    private func currentRadioQuery() -> RadioQuery {
        var query = RadioQuery(limit: Radio.batchLimit, exclude: radioPlayedIDs)
        guard let session = radioSession else { return query }

        switch session.mode {
        case .library:
            break
        case .station(let stationID):
            query.station = stationID
        case .artist(let artistID):
            query.artistID = artistID
        case .seed(let seedTrackID):
            query.seed = seedTrackID
        }
        return query
    }

    private func radioPresentation(for session: RadioSession) -> (
        title: String,
        kind: PlayerState.RadioKind,
        contextID: String
    ) {
        switch session.mode {
        case .library:
            (session.title, .library, "library")
        case .station(let id):
            (session.title, .station, id)
        case .artist(let id):
            (session.title, .artist, id)
        case .seed(let id):
            (session.title, .seed, id)
        }
    }

    @discardableResult
    private func appendRadioTracks(_ newTracks: [Track]) -> Bool {
        guard !newTracks.isEmpty else { return false }

        var queue = state.queue
        let existingIDs = Set(queue.map(\.id))
        for track in newTracks where !existingIDs.contains(track.id) {
            queue.append(track)
        }
        guard queue.count > state.queue.count else { return false }

        state.setQueue(queue)
        return true
    }

    private func recordRadioPlay(_ track: Track) {
        guard state.isRadioMode else { return }
        guard !radioPlayedIDs.contains(track.id) else { return }
        radioPlayedIDs.append(track.id)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPauseIfPaused() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPauseIfPlaying() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func togglePlayPauseIfPaused() {
        if !state.isPlaying { togglePlayPause() }
    }

    private func togglePlayPauseIfPlaying() {
        if state.isPlaying { togglePlayPause() }
    }
}

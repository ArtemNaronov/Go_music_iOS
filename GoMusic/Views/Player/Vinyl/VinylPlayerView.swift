import SwiftUI
import UIKit

/// Turntable-first now playing surface.
struct VinylPlayerView: View {
    let playerService: PlayerService
    var vinylNamespace: Namespace.ID?

    @Environment(PlayerState.self) private var playerState
    @Environment(AppDependencies.self) private var dependencies
    @Namespace private var localVinylNamespace

    @State private var spinAnchorAngle: Double = 0
    @State private var spinAnchorDate: Date?
    @State private var frozenSpinAngle: Double = 0
    @State private var isScrubbing = false
    @State private var scrubTime: TimeInterval = 0
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var showAlbumPanel = false
    @State private var isLiked = false
    @State private var likeBurst = false
    @State private var forceNeedleUp = false
    @State private var swipeConsumed = false
    @State private var discSide: CGFloat = 320
    @State private var dismissDragOffset: CGFloat = 0
    @State private var dismissDragActive = false
    @State private var discScrubLocked = false

    @State private var platterTrackID: String?
    @State private var platterCoverImage: UIImage?
    @State private var platterCoverToken: Int = 0
    @State private var discSlideOffset: CGFloat = 0
    @State private var discSlideYOffset: CGFloat = 0
    @State private var discSlideOpacity: Double = 1
    @State private var discSlideScale: CGFloat = 1
    @State private var discTiltDegrees: Double = 0
    @State private var isChangingDisc = false
    @State private var pendingSwapForward = true
    @State private var pendingVerticalSwap = false
    @State private var lastTrackIndex: Int?
    @State private var discChangeTask: Task<Void, Never>?
    @State private var progressSampleTime: TimeInterval = 0
    @State private var progressSampleDate: Date?
    @State private var accent: Color = VinylTheme.champagne

    private let degreesPerSecond = 33.333 * 360 / 60
    private let discExitDistance: CGFloat = 340

    private var activeNamespace: Namespace.ID {
        vinylNamespace ?? localVinylNamespace
    }

    var body: some View {
        GeometryReader { geo in
            let topInset = WindowSafeArea.top
            let bottomInset = WindowSafeArea.bottom
            let usableHeight = max(geo.size.height - topInset - bottomInset, 320)
            let discSize = min(geo.size.width * 0.78, usableHeight * 0.40, 360)

            ZStack {
                VinylBackgroundView(coverImage: playerState.displayCoverImage)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 16)
                        .padding(.top, 6)

                    Spacer(minLength: 8)

                    turntable(discSize: discSize)
                        .frame(maxWidth: .infinity)

                    Spacer(minLength: 12)

                    VinylProgressView(
                        currentTime: playerState.currentTime,
                        duration: playerState.duration,
                        isSeeking: isScrubbing,
                        seekPreview: scrubTime,
                        isPlaying: playerState.isPlaying,
                        onSeek: beginWaveformScrub,
                        onSeekEnded: endWaveformScrub
                    )

                    if let error = playerState.playbackError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Color(red: 0.95, green: 0.42, blue: 0.38))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                            .padding(.top, 8)
                    } else if playerState.isLoading {
                        Text("Cueing…")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.45))
                            .padding(.top, 8)
                            .phaseAnimator([false, true]) { content, phase in
                                content.opacity(phase ? 1 : 0.35)
                            } animation: { _ in
                                .easeInOut(duration: 0.9)
                            }
                    }

                    Spacer(minLength: 14)

                    if let track = playerState.currentTrack {
                        metadata(track)
                            .padding(.horizontal, 28)
                    } else {
                        ContentUnavailableView("Nothing on the platter", systemImage: "opticaldisc")
                            .foregroundStyle(.white)
                    }

                    Spacer(minLength: 18)

                    VinylPlaybackControlsView(
                        isShuffled: playerState.isShuffled,
                        repeatMode: playerState.repeatMode,
                        isPlaying: playerState.isPlaying,
                        isLiked: isLiked,
                        onShuffle: {
                            playerService.toggleShuffle()
                            VinylHaptics.soft()
                        },
                        onPrevious: { skip(forward: false) },
                        onPlayPause: togglePlayPause,
                        onNext: { skip(forward: true) },
                        onRepeat: {
                            playerService.toggleRepeat()
                            VinylHaptics.soft()
                        },
                        onLike: toggleLike
                    )

                    Spacer(minLength: 12)

                    VinylVolumeSliderView()
                        .padding(.bottom, 4)
                }
                .padding(.top, topInset)
                .padding(.bottom, bottomInset)
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .offset(y: dismissDragOffset)
            .scaleEffect(1 - min(dismissDragOffset / 1200, 0.08), anchor: .bottom)
            .opacity(1 - min(Double(dismissDragOffset / 500), 0.35))
            .onAppear {
                discSide = discSize
                syncLikeState()
                syncPlatterArtwork(force: true)
                accent = ArtworkAccent.color(from: playerState.displayCoverImage)
                platterTrackID = playerState.currentTrack?.id
                lastTrackIndex = playerState.currentIndex
                progressSampleTime = playerState.currentTime
                progressSampleDate = Date()
                if playerState.isPlaying, spinAnchorDate == nil {
                    spinAnchorAngle = frozenSpinAngle
                    spinAnchorDate = Date()
                }
            }
            .onChange(of: discSize) { _, newValue in
                discSide = newValue
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .simultaneousGesture(navigationSwipeGesture)
        .onChange(of: playerState.isPlaying) { _, playing in
            handlePlayingChange(playing)
        }
        .onChange(of: playerState.currentTrack?.id) { oldID, newID in
            handleTrackChange(from: oldID, to: newID)
        }
        .onChange(of: playerState.currentTime) { _, newTime in
            guard !isScrubbing else { return }
            progressSampleTime = newTime
            progressSampleDate = Date()
        }
        .onChange(of: playerState.coverToken) { _, _ in
            guard !isChangingDisc else { return }
            syncPlatterArtwork(force: true)
            accent = ArtworkAccent.color(from: playerState.displayCoverImage)
        }
        .sheet(isPresented: $showQueue) {
            VinylQueueView(
                tracks: playerState.queue,
                currentTrackID: playerState.currentTrack?.id,
                onSelect: { track in
                    prepareSkip(toward: track)
                    playerService.play(track: track, in: playerState.queue)
                    showQueue = false
                }
            )
            .environment(playerState)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showLyrics) {
            VinylLyricsView(
                title: playerState.currentTrack?.title ?? "Track",
                artist: playerState.currentTrack?.artistName
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showAlbumPanel) {
            VinylAlbumPanelView(
                albumTitle: playerState.currentTrack?.albumTitle ?? "Album",
                artistName: playerState.currentTrack?.artistName,
                tracks: albumTracksOnPlatter,
                currentTrackID: playerState.currentTrack?.id,
                onSelect: { track in
                    prepareSkip(toward: track)
                    playerService.play(track: track, in: albumTracksOnPlatter)
                    showAlbumPanel = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .overlay {
            if likeBurst {
                likeBurstOverlay
            }
        }
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.7), trigger: likeBurst)
    }

    // MARK: - Subviews

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                dismissToDock()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close player")

            Spacer(minLength: 0)

            Button {
                showQueue = true
                VinylHaptics.soft()
            } label: {
                Image(systemName: "list.bullet")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Up next")
        }
    }

    private func turntable(discSize: CGFloat) -> some View {
        let spinPaused = !playerState.isPlaying || isScrubbing || isChangingDisc
        let needleTimelinePaused = (!playerState.isPlaying && !isScrubbing) || isChangingDisc
        let armOverflow = discSize * 0.08
        let stageSide = discSize + armOverflow * 2

        return ZStack {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: spinPaused)) { timeline in
                let angle = liveSpinAngle(at: timeline.date)

                VinylDiskView(
                    coverImage: platterCoverImage,
                    coverToken: platterCoverToken,
                    rotation: .degrees(angle),
                    isScrubbing: isScrubbing,
                    namespace: activeNamespace,
                    onAngularScrub: handleAngularScrub,
                    onScrubEnded: endScrub,
                    onCenterTap: togglePlayPause,
                    onCenterDoubleTap: toggleLike,
                    onScrubSessionChanged: { active in
                        discScrubLocked = active
                    },
                    onVerticalEject: { forward in
                        skipAlbum(forward: forward)
                    }
                )
                .frame(width: discSize, height: discSize)
                .offset(x: discSlideOffset, y: discSlideYOffset)
                .scaleEffect(discSlideScale)
                .opacity(discSlideOpacity)
                .rotation3DEffect(
                    .degrees(discTiltDegrees),
                    axis: (x: pendingVerticalSwap ? 1 : 0.15, y: pendingVerticalSwap ? 0 : 1, z: 0),
                    perspective: 0.55
                )
                .allowsHitTesting(!isChangingDisc)
            }
            .frame(width: discSize, height: discSize)
            .frame(width: stageSide, height: stageSide, alignment: .center)

            TimelineView(.animation(minimumInterval: 1 / 30, paused: needleTimelinePaused)) { timeline in
                TonearmView(
                    progress: isChangingDisc ? 0 : livePlaybackProgress(at: timeline.date),
                    isNeedleDown: isNeedleDown,
                    discDiameter: discSize
                )
            }
            .frame(width: stageSide, height: stageSide)
            .zIndex(1)
            .allowsHitTesting(false)
        }
        .padding(.bottom, 12)
        .frame(width: stageSide, height: stageSide + 12)
    }

    private func metadata(_ track: Track) -> some View {
        VStack(spacing: 6) {
            Text(track.title)
                .font(.title.weight(.bold))
                .foregroundStyle(VinylTheme.primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            Text(track.artistName ?? "Unknown Artist")
                .font(.title3.weight(.medium))
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.88), value: track.id)
    }

    private var likeBurstOverlay: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 72, weight: .semibold))
            .foregroundStyle(accent)
            .symbolEffect(.bounce, value: likeBurst)
            .transition(
                .asymmetric(
                    insertion: .scale(scale: 0.4).combined(with: .opacity),
                    removal: .opacity
                )
            )
            .allowsHitTesting(false)
    }

    // MARK: - Derived state

    private var isNeedleDown: Bool {
        playerState.isPlaying && !forceNeedleUp && !playerState.isLoading && !isChangingDisc
    }

    private var albumTracksOnPlatter: [Track] {
        guard let album = playerState.currentTrack?.albumTitle else {
            return playerState.queue
        }
        let sameAlbum = playerState.queue.filter { $0.albumTitle == album }
        return sameAlbum.isEmpty ? playerState.queue : sameAlbum
    }

    private func livePlaybackProgress(at date: Date) -> Double {
        let duration = playerState.duration
        guard duration.isFinite, duration > 0 else { return 0 }

        if isScrubbing {
            return min(max(scrubTime / duration, 0), 1)
        }

        var time = playerState.currentTime
        if playerState.isPlaying, let progressSampleDate {
            time = progressSampleTime + date.timeIntervalSince(progressSampleDate)
        }
        return min(max(time / duration, 0), 1)
    }

    private func liveSpinAngle(at date: Date) -> Double {
        if isScrubbing {
            return frozenSpinAngle
        }
        if playerState.isPlaying, let spinAnchorDate {
            return spinAnchorAngle + date.timeIntervalSince(spinAnchorDate) * degreesPerSecond
        }
        return frozenSpinAngle
    }

    // MARK: - Actions

    private func togglePlayPause() {
        playerService.togglePlayPause()
        VinylHaptics.medium()
    }

    private func toggleLike() {
        guard let track = playerState.currentTrack else { return }
        Task {
            isLiked = await dependencies.likedLibrary.toggleLike(track)
            likeBurst = true
            VinylHaptics.heavy()
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.25)) {
                likeBurst = false
            }
        }
    }

    private func handlePlayingChange(_ playing: Bool) {
        if playing {
            spinAnchorAngle = frozenSpinAngle
            spinAnchorDate = Date()
        } else {
            if let spinAnchorDate {
                frozenSpinAngle = spinAnchorAngle + Date().timeIntervalSince(spinAnchorDate) * degreesPerSecond
            }
            spinAnchorDate = nil
            withAnimation(.interpolatingSpring(stiffness: 38, damping: 14)) {
                frozenSpinAngle += 56
            }
        }
    }

    private func skip(forward: Bool, vertical: Bool = false) {
        pendingSwapForward = forward
        pendingVerticalSwap = vertical
        if forward {
            playerService.next()
        } else {
            playerService.previous()
        }
        VinylHaptics.rigid()
    }

    private func skipAlbum(forward: Bool) {
        guard let currentIndex = playerState.currentIndex else {
            skip(forward: forward, vertical: true)
            return
        }
        let queue = playerState.queue
        let currentAlbum = queue[currentIndex].albumTitle
        let indices = forward
            ? Array((currentIndex + 1)..<queue.count) + Array(0..<currentIndex)
            : Array(stride(from: currentIndex - 1, through: 0, by: -1))
                + Array(stride(from: queue.count - 1, through: currentIndex + 1, by: -1))

        if let target = indices.first(where: { queue[$0].albumTitle != currentAlbum }) {
            pendingSwapForward = forward
            pendingVerticalSwap = true
            playerService.play(track: queue[target], in: queue)
            VinylHaptics.rigid()
        } else {
            skip(forward: forward, vertical: true)
        }
    }

    private func prepareSkip(toward track: Track) {
        if let currentIndex = playerState.currentIndex,
           let nextIndex = playerState.queue.firstIndex(of: track) {
            pendingSwapForward = nextIndex >= currentIndex
        } else {
            pendingSwapForward = true
        }
        pendingVerticalSwap = false
    }

    private func handleTrackChange(from oldID: String?, to newID: String?) {
        syncLikeState()

        guard let oldID, let newID, oldID != newID else {
            platterTrackID = newID
            lastTrackIndex = playerState.currentIndex
            syncPlatterArtwork(force: true)
            return
        }

        let forward = resolveSwapForward(
            from: lastTrackIndex,
            to: playerState.currentIndex,
            fallback: pendingSwapForward
        )
        let vertical = pendingVerticalSwap
        lastTrackIndex = playerState.currentIndex
        pendingSwapForward = true
        pendingVerticalSwap = false
        runDiscChangeAnimation(forward: forward, vertical: vertical, incomingTrackID: newID)
    }

    private func resolveSwapForward(from oldIndex: Int?, to newIndex: Int?, fallback: Bool) -> Bool {
        guard let oldIndex, let newIndex else { return fallback }
        if newIndex == oldIndex + 1 { return true }
        if newIndex == oldIndex - 1 { return false }
        if oldIndex == (playerState.queue.count - 1), newIndex == 0 { return true }
        if oldIndex == 0, newIndex == (playerState.queue.count - 1) { return false }
        return fallback
    }

    private func runDiscChangeAnimation(forward: Bool, vertical: Bool, incomingTrackID: String) {
        discChangeTask?.cancel()
        forceNeedleUp = true
        isChangingDisc = true
        freezeSpin()

        if abs(discSlideOffset) > 1 || abs(discSlideYOffset) > 1 {
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                discSlideOffset = 0
                discSlideYOffset = 0
                discSlideOpacity = 1
                discSlideScale = 1
                discTiltDegrees = 0
            }
        }

        let exitX: CGFloat = vertical ? 0 : (forward ? -discExitDistance : discExitDistance)
        let enterX: CGFloat = vertical ? 0 : (forward ? discExitDistance : -discExitDistance)
        let exitY: CGFloat = vertical ? (forward ? discExitDistance : -discExitDistance) : 0
        let enterY: CGFloat = vertical ? (forward ? -discExitDistance : discExitDistance) : 0

        discChangeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }

            withAnimation(.spring(response: 0.48, dampingFraction: 0.88)) {
                discSlideOffset = exitX
                discSlideYOffset = exitY
                discSlideOpacity = 0.15
                discSlideScale = 0.86
                discTiltDegrees = vertical ? (forward ? 12 : -12) : (forward ? -18 : 18)
            }

            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }

            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                discSlideOffset = enterX
                discSlideYOffset = enterY
                discSlideOpacity = 0.2
                discSlideScale = 0.88
                discTiltDegrees = vertical ? (forward ? -10 : 10) : (forward ? 16 : -16)
                frozenSpinAngle = Double.random(in: -24...24)
                spinAnchorAngle = frozenSpinAngle
                spinAnchorDate = nil
                progressSampleTime = 0
                progressSampleDate = Date()
                platterTrackID = incomingTrackID
                syncPlatterArtwork(force: true)
            }

            withAnimation(.spring(response: 0.58, dampingFraction: 0.84)) {
                discSlideOffset = 0
                discSlideYOffset = 0
                discSlideOpacity = 1
                discSlideScale = 1
                discTiltDegrees = 0
            }

            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }

            isChangingDisc = false
            forceNeedleUp = false
            syncPlatterArtwork(force: true)

            if playerState.isPlaying {
                spinAnchorAngle = frozenSpinAngle
                spinAnchorDate = Date()
            }

            VinylHaptics.soft()
        }
    }

    private func freezeSpin() {
        if let spinAnchorDate {
            frozenSpinAngle = spinAnchorAngle + Date().timeIntervalSince(spinAnchorDate) * degreesPerSecond
        }
        spinAnchorDate = nil
    }

    private func syncPlatterArtwork(force: Bool) {
        guard force || !isChangingDisc else { return }
        if let image = playerState.displayCoverImage,
           playerState.currentTrack?.id == platterTrackID || platterTrackID == nil {
            platterCoverImage = image
            platterCoverToken = playerState.coverToken
        } else if playerState.currentTrack?.id == platterTrackID {
            platterCoverImage = nil
            platterCoverToken = playerState.coverToken
        }
    }

    private func syncLikeState() {
        if let id = playerState.currentTrack?.id {
            isLiked = dependencies.likedLibrary.contains(id)
        } else {
            isLiked = false
        }
    }

    private func handleAngularScrub(_ delta: Angle) {
        let duration = playerState.duration
        guard duration.isFinite, duration > 0 else { return }

        if !isScrubbing {
            beginScrubSession(at: playerState.currentTime)
        }

        let secondsPerRevolution = max(min(duration / 6, 20), 8)
        scrubTime = min(max(scrubTime + delta.degrees / 360 * secondsPerRevolution, 0), duration)
        frozenSpinAngle += delta.degrees
    }

    private func beginWaveformScrub(_ time: TimeInterval) {
        if !isScrubbing {
            beginScrubSession(at: playerState.currentTime)
        }
        let duration = playerState.duration
        scrubTime = min(max(time, 0), duration.isFinite ? duration : time)
    }

    private func endWaveformScrub(_ time: TimeInterval) {
        let duration = playerState.duration
        scrubTime = min(max(time, 0), duration.isFinite ? duration : time)
        endScrub()
    }

    private func beginScrubSession(at time: TimeInterval) {
        isScrubbing = true
        scrubTime = time
        if let spinAnchorDate {
            frozenSpinAngle = spinAnchorAngle + Date().timeIntervalSince(spinAnchorDate) * degreesPerSecond
        }
        spinAnchorDate = nil
        VinylHaptics.soft()
    }

    private func endScrub() {
        guard isScrubbing else { return }
        playerService.seek(to: scrubTime)
        isScrubbing = false
        progressSampleTime = scrubTime
        progressSampleDate = Date()
        if playerState.isPlaying {
            spinAnchorAngle = frozenSpinAngle
            spinAnchorDate = Date()
        }
        VinylHaptics.medium()
    }

    private func dismissToDock() {
        withAnimation(VinylTheme.discSpring) {
            dismissDragOffset = 0
            playerService.dismissNowPlaying()
        }
        VinylHaptics.soft()
    }

    /// Gesture contract:
    /// Disc zone vertical → eject album · lower zone up → queue · down → interactive collapse
    /// Horizontal: left → album · right → lyrics
    /// Suppressed while disc scrub is armed.
    private var navigationSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onChanged { value in
                guard !isScrubbing, !discScrubLocked else { return }

                let dx = value.translation.width
                let dy = value.translation.height
                let startedOnDisc = value.startLocation.y < discSide + 100
                let startedInLowerChrome = value.startLocation.y > discSide + 160

                // Interactive collapse — lower half, mostly downward.
                if !swipeConsumed,
                   (startedInLowerChrome || (!startedOnDisc && dy > 0)),
                   dy > abs(dx) * 1.2,
                   dy > 0 {
                    dismissDragActive = true
                    dismissDragOffset = max(0, dy)
                    return
                }

                guard !swipeConsumed, !dismissDragActive else { return }

                if abs(dx) > abs(dy), abs(dx) > 80 {
                    swipeConsumed = true
                    if dx < 0 {
                        showAlbumPanel = true
                    } else {
                        showLyrics = true
                    }
                    VinylHaptics.soft()
                    return
                }

                guard abs(dy) > abs(dx) * 1.25, abs(dy) > 100 else { return }
                // Disc-zone album eject is handled by VinylDiskView.onVerticalEject.
                guard !startedOnDisc else { return }
                swipeConsumed = true

                if dy < 0 {
                    showQueue = true
                    VinylHaptics.soft()
                }
            }
            .onEnded { value in
                if dismissDragActive {
                    let shouldDismiss = dismissDragOffset > 140 || value.predictedEndTranslation.height > 280
                    if shouldDismiss {
                        dismissToDock()
                    } else {
                        withAnimation(VinylTheme.dockSpring) {
                            dismissDragOffset = 0
                        }
                    }
                    dismissDragActive = false
                }
                swipeConsumed = false
            }
    }
}

#Preview("Vinyl Player") {
    Text("Open from dock vinyl in the running app")
        .preferredColorScheme(.dark)
}

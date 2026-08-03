import SwiftUI

/// Personal collection shelves — not a track feed.
struct HomeView: View {
    @Bindable var viewModel: HomeViewModel
    let playerService: PlayerService
    var stationsViewModel: StationsViewModel?
    var likedSongsViewModel: LikedSongsViewModel?
    var onOpenSearch: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenArtists: (() -> Void)?

    @Environment(PlayerState.self) private var playerState
    @Environment(AppDependencies.self) private var dependencies
    @FocusState private var isMoodFieldFocused: Bool

    private let shelfPreviewCount = 12

    var body: some View {
        @Bindable var likedLibrary = dependencies.likedLibrary
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VinylTheme.shelfSpacing) {
                    header

                    if let error = viewModel.errorMessage {
                        ErrorBanner(message: error)
                            .padding(.horizontal, VinylTheme.screenPadding)
                    }

                    if viewModel.isLoading, !viewModel.hasLoadedContent {
                        loadingSkeleton
                    } else if viewModel.libraryTrackCount == 0, !viewModel.isLoading {
                        emptyState
                    } else {
                        radioHero
                            .padding(.horizontal, VinylTheme.screenPadding)

                        if !viewModel.recentlyPlayed.isEmpty {
                            sleeveShelf(
                                title: "Recently Played",
                                tracks: viewModel.recentlyPlayed,
                                seeAllTitle: "Recently Played"
                            )
                        }

                        if let likedSongsViewModel {
                            likedShelf(
                                tracks: likedLibrary.tracks,
                                destination: LikedSongsView(viewModel: likedSongsViewModel)
                            )
                        }

                        if !viewModel.recentlyAdded.isEmpty {
                            sleeveShelf(
                                title: "Recently Added",
                                tracks: viewModel.recentlyAdded,
                                seeAllTitle: "Recently Added"
                            )
                        }

                        listenBlock

                        if !viewModel.featuredArtists.isEmpty {
                            artistsShelf
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, VinylTheme.shelfSpacing)
            }
            .scrollIndicators(.hidden)
            .background { collectionAtmosphere }
            .navigationBarHidden(true)
            .refreshable {
                await viewModel.load(forceRefreshLLM: true)
            }
            .task {
                await viewModel.load()
                await likedLibrary.refresh()
            }
            .onChange(of: playerState.currentTrack?.id) { _, _ in
                viewModel.refreshLocalHistory()
            }
            .onReceive(NotificationCenter.default.publisher(for: AppNotification.likedTracksDidChange)) { _ in
                Task { await likedLibrary.refresh() }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Atmosphere

    private var collectionAtmosphere: some View {
        ZStack {
            VinylTheme.void
            RadialGradient(
                colors: [
                    VinylTheme.champagne.opacity(0.08),
                    VinylTheme.void.opacity(0)
                ],
                center: UnitPoint(x: 0.15, y: 0.0),
                startRadius: 10,
                endRadius: 380
            )
            RadialGradient(
                colors: [
                    Color(white: 0.12).opacity(0.35),
                    VinylTheme.void.opacity(0)
                ],
                center: UnitPoint(x: 0.85, y: 0.35),
                startRadius: 20,
                endRadius: 320
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Collection")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(VinylTheme.primaryText)

                if let count = viewModel.libraryTrackCount, count > 0 {
                    Text("\(count.formatted()) tracks on the shelf")
                        .font(.subheadline)
                        .foregroundStyle(VinylTheme.secondaryText)
                } else {
                    Text("Your personal vinyl library")
                        .font(.subheadline)
                        .foregroundStyle(VinylTheme.secondaryText)
                }
            }

            Spacer(minLength: 0)

            if let onOpenSearch {
                Button(action: onOpenSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(VinylTheme.primaryText)
                        .frame(width: 40, height: 40)
                        .background(VinylTheme.elevated, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search")
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, VinylTheme.screenPadding)
        .padding(.top, 12)
    }

    // MARK: - Empty / Loading

    private var emptyState: some View {
        VStack(spacing: 20) {
            ContentUnavailableView(
                "No Music Yet",
                systemImage: "opticaldisc",
                description: Text("Add music to your server, then pull to refresh.")
            )
            .foregroundStyle(VinylTheme.secondaryText)

            if let onOpenSettings {
                Button(action: onOpenSettings) {
                    Text("Open Settings")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(VinylTheme.void)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(VinylTheme.champagne, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .padding(.horizontal, VinylTheme.screenPadding)
    }

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: VinylTheme.shelfSpacing) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(VinylTheme.elevated)
                .frame(height: 148)
                .padding(.horizontal, VinylTheme.screenPadding)
                .redacted(reason: .placeholder)

            VStack(alignment: .leading, spacing: 14) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(VinylTheme.elevated)
                    .frame(width: 140, height: 18)
                    .padding(.horizontal, VinylTheme.screenPadding)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 10) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(VinylTheme.elevated)
                                    .frame(width: VinylTheme.sleeveSize, height: VinylTheme.sleeveSize)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(VinylTheme.elevated)
                                    .frame(width: 110, height: 12)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(VinylTheme.elevated)
                                    .frame(width: 80, height: 10)
                            }
                        }
                    }
                    .padding(.horizontal, VinylTheme.screenPadding)
                }
            }
            .redacted(reason: .placeholder)
        }
        .accessibilityLabel("Loading collection")
    }

    // MARK: - Go Radio hero

    private var radioHero: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                RadioPlatterView(
                    isActive: isLibraryRadioActive,
                    isPlaying: isLibraryRadioActive && playerState.isPlaying,
                    coverImage: isLibraryRadioActive ? playerState.displayCoverImage : nil
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text(isLibraryRadioActive ? (playerState.radioTitle ?? "Go Radio") : "Go Radio")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(VinylTheme.primaryText)
                        .lineLimit(1)

                    Text(radioShelfSubtitle)
                        .font(.caption)
                        .foregroundStyle(VinylTheme.secondaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await viewModel.startRadio() }
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.isStartingRadio {
                            ProgressView()
                                .tint(VinylTheme.void)
                        } else {
                            Image(systemName: isLibraryRadioActive && playerState.isPlaying ? "pause.fill" : "play.fill")
                                .font(.body.weight(.semibold))
                                .offset(x: isLibraryRadioActive && playerState.isPlaying ? 0 : 1)
                        }
                        Text(isLibraryRadioActive && playerState.isPlaying ? "Pause" : "Play")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(VinylTheme.void)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(VinylTheme.champagne, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled((viewModel.libraryTrackCount ?? 0) == 0 || viewModel.isStartingRadio)

                Button {
                    Task { await viewModel.restartRadio() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.semibold))
                        Text("Shuffle")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(VinylTheme.champagne)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        Capsule()
                            .strokeBorder(VinylTheme.champagne.opacity(0.45), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled((viewModel.libraryTrackCount ?? 0) == 0 || viewModel.isStartingRadio)
                .accessibilityLabel("Shuffle again")
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(VinylTheme.elevated)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(VinylTheme.champagne.opacity(0.12), lineWidth: 1)
                }
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint("Plays random sides from your collection")
    }

    // MARK: - Listen block (Mood + Stations)

    @ViewBuilder
    private var listenBlock: some View {
        let showMood = viewModel.isLLMAvailable
        let showStations = stationsViewModel != nil
        if showMood || showStations {
            VStack(alignment: .leading, spacing: 14) {
                Text("Listen")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(VinylTheme.primaryText)
                    .padding(.horizontal, VinylTheme.screenPadding)

                VStack(spacing: 12) {
                    if showMood {
                        moodCard
                    }
                    if let stationsViewModel {
                        NavigationLink {
                            StationsView(viewModel: stationsViewModel, playerService: playerService)
                        } label: {
                            stationsCardLabel
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, VinylTheme.screenPadding)
            }
        }
    }

    private var moodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(VinylTheme.champagne)
                    .frame(width: 36, height: 36)
                    .background(VinylTheme.plinth, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Mood")
                        .font(.headline)
                        .foregroundStyle(VinylTheme.primaryText)
                    Text("Describe a feeling — get a mix")
                        .font(.caption)
                        .foregroundStyle(VinylTheme.secondaryText)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                TextField("calm evening", text: $viewModel.moodText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(VinylTheme.plinth, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(VinylTheme.primaryText)
                    .focused($isMoodFieldFocused)
                    .submitLabel(.go)
                    .onSubmit {
                        Task { await viewModel.startMoodRadio() }
                    }

                Button {
                    isMoodFieldFocused = false
                    Task { await viewModel.startMoodRadio() }
                } label: {
                    Group {
                        if viewModel.isStartingMoodRadio {
                            ProgressView()
                                .tint(VinylTheme.void)
                        } else {
                            Image(systemName: moodPlaySymbol)
                                .font(.body.weight(.semibold))
                                .offset(x: isMoodRadioActive && playerState.isPlaying ? 0 : 1)
                        }
                    }
                    .foregroundStyle(VinylTheme.void)
                    .frame(width: 46, height: 46)
                    .background(VinylTheme.champagne, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canStartMoodRadio && !isMoodRadioActive)
                .opacity(viewModel.canStartMoodRadio || isMoodRadioActive ? 1 : 0.4)
                .accessibilityLabel(moodAccessibilityLabel)
                .contextMenu {
                    Button {
                        Task { await viewModel.startMoodRadio(forceRestart: true) }
                    } label: {
                        Label("New mood mix", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.moodChipSource, id: \.self) { suggestion in
                        Button {
                            Task { await viewModel.playMoodSuggestion(suggestion) }
                        } label: {
                            Text(suggestion)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(
                                    viewModel.moodText == suggestion
                                        ? VinylTheme.champagne
                                        : VinylTheme.secondaryText
                                )
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .strokeBorder(
                                            viewModel.moodText == suggestion
                                                ? VinylTheme.champagne.opacity(0.55)
                                                : Color.white.opacity(0.08),
                                            lineWidth: 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled((viewModel.libraryTrackCount ?? 0) == 0 || viewModel.isStartingMoodRadio)
                    }
                }
            }
        }
        .padding(16)
        .background(listenCardBackground)
    }

    private var stationsCardLabel: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(VinylTheme.plinth)
                    .frame(width: 52, height: 52)
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.6)
                        .frame(width: 28 + CGFloat(i) * 8, height: 28 + CGFloat(i) * 8)
                }
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(VinylTheme.champagne)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Stations")
                    .font(.headline)
                    .foregroundStyle(VinylTheme.primaryText)
                Text("Tagged radio from your library")
                    .font(.caption)
                    .foregroundStyle(VinylTheme.secondaryText)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(VinylTheme.tertiaryText)
        }
        .padding(16)
        .background(listenCardBackground)
    }

    private var listenCardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(VinylTheme.elevated)
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
            }
    }

    // MARK: - Shelves

    private func shelfHeader<Destination: View>(
        title: String,
        seeAllLabel: String = "See all",
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(VinylTheme.primaryText)

            Spacer(minLength: 8)

            NavigationLink {
                destination()
            } label: {
                HStack(spacing: 4) {
                    Text(seeAllLabel)
                        .font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(VinylTheme.champagne)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, VinylTheme.screenPadding)
    }

    private func likedShelf<Destination: View>(tracks: [Track], destination: Destination) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            shelfHeader(title: "Liked Songs", seeAllLabel: tracks.isEmpty ? "Open" : "See all") {
                destination
            }

            if tracks.isEmpty {
                Text("Heart tracks while listening")
                    .font(.caption)
                    .foregroundStyle(VinylTheme.secondaryText)
                    .padding(.horizontal, VinylTheme.screenPadding)
            } else {
                sleeveRow(tracks: Array(tracks.prefix(shelfPreviewCount)))
            }
        }
    }

    private func sleeveShelf(title: String, tracks: [Track], seeAllTitle: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            shelfHeader(title: title) {
                CollectionTrackListView(
                    title: seeAllTitle,
                    tracks: tracks,
                    playerService: playerService
                )
            }

            sleeveRow(tracks: Array(tracks.prefix(shelfPreviewCount)))
        }
    }

    private func sleeveRow(tracks: [Track]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(tracks) { track in
                    PlayTrackButton(
                        track: track,
                        queue: tracks,
                        presentsNowPlaying: false,
                        playerService: playerService
                    ) {
                        CollectionSleeveCard(
                            track: track,
                            isNowPlaying: playerState.currentTrack?.id == track.id,
                            isPlaying: playerState.isPlaying
                        )
                    }
                }
            }
            .padding(.horizontal, VinylTheme.screenPadding)
            .padding(.vertical, 4)
        }
    }

    private var artistsShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Artists")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(VinylTheme.primaryText)

                Spacer(minLength: 8)

                if let onOpenArtists {
                    Button(action: onOpenArtists) {
                        HStack(spacing: 4) {
                            Text("See all")
                                .font(.subheadline.weight(.medium))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(VinylTheme.champagne)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, VinylTheme.screenPadding)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(viewModel.featuredArtists) { artist in
                        NavigationLink {
                            ArtistAlbumsView(artist: artist)
                        } label: {
                            ArtistOrbCard(artist: artist)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, VinylTheme.screenPadding)
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - State helpers

    private var isLibraryRadioActive: Bool {
        playerState.isRadioMode
            && playerState.radioKind == .library
            && playerState.hasQueue
    }

    private var radioShelfSubtitle: String {
        if isLibraryRadioActive {
            if playerState.isOfflineRadioFallback {
                return "Playing downloaded likes offline"
            }
            if let track = playerState.currentTrack {
                let artist = track.artistName ?? "Unknown Artist"
                return playerState.isPlaying
                    ? "Now: \(track.title) · \(artist)"
                    : "Paused · \(track.title)"
            }
            return "Playing from your collection"
        }
        return "Random sides from the shelf"
    }

    private var isMoodRadioActive: Bool {
        playerState.isRadioMode
            && playerState.radioKind == .mood
            && playerState.hasQueue
    }

    private var moodPlaySymbol: String {
        isMoodRadioActive && playerState.isPlaying ? "pause.fill" : "play.fill"
    }

    private var moodAccessibilityLabel: String {
        if isMoodRadioActive && playerState.isPlaying {
            return "Pause mood radio"
        }
        if isMoodRadioActive {
            return "Resume mood radio"
        }
        return "Play mood radio"
    }
}

// MARK: - Radio platter

private struct RadioPlatterView: View {
    let isActive: Bool
    let isPlaying: Bool
    let coverImage: UIImage?

    @State private var spinAnchorAngle: Double = 0
    @State private var spinAnchorDate: Date?
    @State private var frozenAngle: Double = 0

    private let size: CGFloat = 88
    private let degreesPerSecond = 33.333 * 360 / 60

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { timeline in
            platter(angle: liveAngle(at: timeline.date))
        }
        .onChange(of: isPlaying) { _, playing in
            if playing {
                spinAnchorAngle = frozenAngle
                spinAnchorDate = Date()
            } else if let spinAnchorDate {
                frozenAngle = spinAnchorAngle + Date().timeIntervalSince(spinAnchorDate) * degreesPerSecond
                self.spinAnchorDate = nil
            }
        }
        .onAppear {
            if isPlaying {
                spinAnchorAngle = frozenAngle
                spinAnchorDate = Date()
            }
        }
    }

    private func platter(angle: Double) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.22),
                            Color(white: 0.08),
                            Color.black
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: size / 2
                    )
                )
                .overlay {
                    Circle()
                        .strokeBorder(VinylTheme.champagne.opacity(isActive ? 0.35 : 0.14), lineWidth: 1)
                }

            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5)
                    .padding(CGFloat(i) * 5 + 8)
            }

            Group {
                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Circle()
                        .fill(VinylTheme.plinth)
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(VinylTheme.champagne.opacity(0.7))
                }
            }
            .frame(width: size * 0.36, height: size * 0.36)
            .clipShape(Circle())

            Circle()
                .fill(Color.black.opacity(0.9))
                .frame(width: 6, height: 6)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        .rotationEffect(.degrees(angle))
    }

    private func liveAngle(at date: Date) -> Double {
        if isPlaying, let spinAnchorDate {
            return spinAnchorAngle + date.timeIntervalSince(spinAnchorDate) * degreesPerSecond
        }
        return frozenAngle
    }
}

// MARK: - Track list (See all)

private struct CollectionTrackListView: View {
    let title: String
    let tracks: [Track]
    let playerService: PlayerService

    var body: some View {
        List {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    playerService.play(tracks: tracks, startAt: index, shuffled: false)
                } label: {
                    TrackRowView(track: track)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(VinylTheme.elevated)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(VinylTheme.void.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Cards

private struct CollectionSleeveCard: View {
    let track: Track
    var isNowPlaying: Bool = false
    var isPlaying: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .trailing) {
                // Disc peeking behind the sleeve
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(white: 0.18),
                                Color(white: 0.05),
                                Color.black
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: VinylTheme.sleeveSize * 0.42
                        )
                    )
                    .overlay {
                        ForEach(0..<3, id: \.self) { i in
                            Circle()
                                .strokeBorder(Color.white.opacity(0.05), lineWidth: 0.5)
                                .padding(CGFloat(i) * 7 + 10)
                        }
                    }
                    .frame(
                        width: VinylTheme.sleeveSize * 0.92,
                        height: VinylTheme.sleeveSize * 0.92
                    )
                    .offset(x: 14)
                    .opacity(0.9)

                CachedCoverImage(
                    trackID: track.id,
                    hasCover: track.hasCover == true,
                    maxPixelSize: 320,
                    cornerRadius: 3
                )
                .frame(width: VinylTheme.sleeveSize, height: VinylTheme.sleeveSize)
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.4), radius: 14, y: 8)

                if isNowPlaying {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(VinylTheme.champagne, lineWidth: 2)
                        .frame(width: VinylTheme.sleeveSize, height: VinylTheme.sleeveSize)

                    Image(systemName: isPlaying ? "waveform" : "pause.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VinylTheme.champagne)
                        .padding(8)
                        .background(.black.opacity(0.55), in: Circle())
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isPlaying)
                }
            }
            .frame(width: VinylTheme.sleeveSize + 14, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isNowPlaying ? VinylTheme.champagne : VinylTheme.primaryText)
                    .lineLimit(2)
                Text(track.artistName ?? "Unknown Artist")
                    .font(.caption)
                    .foregroundStyle(VinylTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(width: VinylTheme.sleeveSize, alignment: .topLeading)
        }
        .accessibilityAddTraits(isNowPlaying ? .isSelected : [])
    }
}

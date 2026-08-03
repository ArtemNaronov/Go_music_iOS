import SwiftUI

struct ArtistsView: View {
    @Bindable var viewModel: ArtistsViewModel

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.artists.isEmpty {
                    loadingSkeleton
                } else if viewModel.artists.isEmpty {
                    emptyState
                } else {
                    artistsList
                }
            }
            .navigationTitle("Artists")
            .searchable(text: $viewModel.searchText, prompt: "Search artists")
            .toolbarBackground(VinylTheme.void, for: .navigationBar)
            .scrollContentBackground(.hidden)
            .background { artistsAtmosphere }
            .preferredColorScheme(.dark)
            .onChange(of: viewModel.searchText) { _, _ in
                viewModel.onSearchTextChanged()
            }
            .refreshable {
                await viewModel.reload()
            }
            .task {
                await viewModel.onAppear()
            }
        }
    }

    // MARK: - List

    private var artistsList: some View {
        List {
            if let error = viewModel.errorMessage {
                Section {
                    ErrorBanner(message: error)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            ForEach(viewModel.letterSections) { section in
                Section {
                    ForEach(section.artists) { artist in
                        NavigationLink {
                            ArtistAlbumsView(artist: artist)
                        } label: {
                            ArtistRowView(artist: artist)
                        }
                        .listRowBackground(VinylTheme.elevated.opacity(0.55))
                        .listRowSeparatorTint(Color.white.opacity(0.06))
                        .task {
                            await viewModel.loadMoreIfNeeded(currentItem: artist)
                        }
                    }
                } header: {
                    Text(section.letter)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VinylTheme.champagne)
                        .tracking(1)
                }
            }

            if viewModel.isLoadingMore {
                Section {
                    LoadMoreProgressView()
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Empty / Loading

    private var emptyState: some View {
        Group {
            if viewModel.hasActiveSearch {
                ContentUnavailableView.search(text: viewModel.searchText)
                    .foregroundStyle(VinylTheme.secondaryText)
            } else if let error = viewModel.errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load Artists", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") {
                        Task { await viewModel.reload() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(VinylTheme.champagne)
                    .foregroundStyle(VinylTheme.void)
                }
                .foregroundStyle(VinylTheme.secondaryText)
            } else {
                ContentUnavailableView(
                    "No Artists Yet",
                    systemImage: "person.2",
                    description: Text("Add music to your server, then pull to refresh.")
                )
                .foregroundStyle(VinylTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var loadingSkeleton: some View {
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { _ in
                HStack(spacing: 14) {
                    Circle()
                        .fill(VinylTheme.elevated)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(VinylTheme.elevated)
                            .frame(width: 140, height: 12)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(VinylTheme.elevated)
                            .frame(width: 70, height: 10)
                    }
                    Spacer()
                }
                .padding(.horizontal, VinylTheme.screenPadding)
                .padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading artists")
    }

    private var artistsAtmosphere: some View {
        ZStack {
            VinylTheme.void
            RadialGradient(
                colors: [
                    VinylTheme.champagne.opacity(0.06),
                    VinylTheme.void.opacity(0)
                ],
                center: UnitPoint(x: 0.2, y: 0.0),
                startRadius: 10,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Artist albums

struct ArtistAlbumsView: View {
    let artist: Artist

    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        ArtistAlbumsContainerView(
            artist: artist,
            musicRepository: dependencies.musicRepository,
            playerService: dependencies.playerService
        )
    }
}

private struct ArtistAlbumsContainerView: View {
    @State private var viewModel: ArtistAlbumsViewModel
    let playerService: PlayerService

    @Environment(PlayerState.self) private var playerState

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    init(artist: Artist, musicRepository: MusicRepository, playerService: PlayerService) {
        self.playerService = playerService
        _viewModel = State(initialValue: ArtistAlbumsViewModel(
            artist: artist,
            musicRepository: musicRepository
        ))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        Group {
            if viewModel.isLoading && viewModel.albums.isEmpty {
                ProgressView()
                    .tint(VinylTheme.champagne)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Loading albums")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let error = viewModel.errorMessage {
                            ErrorBanner(message: error)
                        }

                        artistHero
                        artistRadioCard

                        if viewModel.albums.isEmpty {
                            ContentUnavailableView(
                                "No Albums",
                                systemImage: "opticaldisc",
                                description: Text("This artist has no albums yet.")
                            )
                            .foregroundStyle(VinylTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        } else {
                            Text("Albums")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(VinylTheme.primaryText)

                            LazyVGrid(columns: columns, spacing: 20) {
                                ForEach(viewModel.albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(album: album)
                                    } label: {
                                        AlbumGridItem(album: album, showsArtistName: false)
                                    }
                                    .buttonStyle(.plain)
                                    .task {
                                        await viewModel.loadMoreIfNeeded(currentItem: album)
                                    }
                                }

                                if viewModel.isLoadingMore {
                                    LoadMoreProgressView()
                                        .tint(VinylTheme.champagne)
                                        .gridCellColumns(2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, VinylTheme.screenPadding)
                    .padding(.top, 8)
                    .padding(.bottom, VinylTheme.shelfSpacing)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background {
            ZStack {
                VinylTheme.void
                RadialGradient(
                    colors: [
                        VinylTheme.champagne.opacity(0.07),
                        VinylTheme.void.opacity(0)
                    ],
                    center: UnitPoint(x: 0.15, y: 0.05),
                    startRadius: 8,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        }
        .navigationTitle(viewModel.artist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(VinylTheme.void, for: .navigationBar)
        .preferredColorScheme(.dark)
        .refreshable {
            await viewModel.reload()
        }
        .task {
            await viewModel.load()
        }
    }

    private var artistHero: some View {
        HStack(spacing: 16) {
            ArtistMonogramView(name: viewModel.artist.name, size: 88)
                .shadow(color: .black.opacity(0.4), radius: 14, y: 8)

            VStack(alignment: .leading, spacing: 6) {
                Text(viewModel.artist.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(VinylTheme.primaryText)
                    .lineLimit(2)

                if let meta = artistMetaLine {
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(VinylTheme.secondaryText)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var artistMetaLine: String? {
        var parts: [String] = []
        if let albums = viewModel.artist.albumCount, albums > 0 {
            parts.append("\(albums) album\(albums == 1 ? "" : "s")")
        } else if !viewModel.albums.isEmpty {
            parts.append("\(viewModel.albums.count)+ albums")
        }
        if let tracks = viewModel.artist.trackCount, tracks > 0 {
            parts.append("\(tracks) tracks")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var artistRadioCard: some View {
        let active = viewModel.isArtistRadioActive(playerState: playerState)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(VinylTheme.plinth)
                        .frame(width: 56, height: 56)
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.6)
                            .frame(width: 28 + CGFloat(i) * 8, height: 28 + CGFloat(i) * 8)
                    }
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(VinylTheme.champagne)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(viewModel.artist.name) Radio")
                        .font(.headline)
                        .foregroundStyle(VinylTheme.primaryText)
                        .lineLimit(1)
                    Text(active
                         ? (playerState.isPlaying
                            ? (playerState.currentTrack.map { "Now: \($0.title)" } ?? "Playing")
                            : "Paused")
                         : "Shuffled sides by this artist")
                        .font(.caption)
                        .foregroundStyle(VinylTheme.secondaryText)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button {
                    Task { await viewModel.startArtistRadio(playerService: playerService) }
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.isStartingArtistRadio {
                            ProgressView()
                                .tint(VinylTheme.void)
                        } else {
                            Image(systemName: active && playerState.isPlaying ? "pause.fill" : "play.fill")
                                .font(.body.weight(.semibold))
                                .offset(x: active && playerState.isPlaying ? 0 : 1)
                        }
                        Text(active && playerState.isPlaying ? "Pause" : "Play")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(VinylTheme.void)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(VinylTheme.champagne, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isStartingArtistRadio)

                Button {
                    Task {
                        await viewModel.startArtistRadio(
                            playerService: playerService,
                            forceRestart: true
                        )
                    }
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
                .disabled(viewModel.isStartingArtistRadio)
                .accessibilityLabel("Shuffle again")
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(VinylTheme.elevated)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(VinylTheme.champagne.opacity(0.12), lineWidth: 1)
                }
        }
    }
}

import SwiftUI

struct AlbumDetailView: View {
    let album: Album

    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        AlbumDetailContainerView(
            album: album,
            musicRepository: dependencies.musicRepository,
            playerService: dependencies.playerService,
            imageLoader: dependencies.imageLoader
        )
    }
}

private struct AlbumDetailContainerView: View {
    @State private var viewModel: AlbumDetailViewModel
    @State private var artworkAccent = VinylTheme.champagne
    private let playerService: PlayerService
    private let imageLoader: ImageLoader

    @Environment(PlayerState.self) private var playerState

    init(
        album: Album,
        musicRepository: MusicRepository,
        playerService: PlayerService,
        imageLoader: ImageLoader
    ) {
        _viewModel = State(initialValue: AlbumDetailViewModel(
            album: album,
            musicRepository: musicRepository
        ))
        self.playerService = playerService
        self.imageLoader = imageLoader
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let sides = VinylSideLayout.groups(for: viewModel.tracks)
        let sideBStart = sides.first(where: { $0.side == .b })?.entries.first?.index.globalIndex

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AlbumCoverImage(album: viewModel.album, cornerRadius: 3, maxPixelSize: 512)
                    .frame(maxWidth: 280)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text(viewModel.album.title)
                        .font(.title.bold())
                        .foregroundStyle(VinylTheme.primaryText)
                        .multilineTextAlignment(.leading)

                    Text(viewModel.album.artistName ?? "Unknown Artist")
                        .font(.title3)
                        .foregroundStyle(VinylTheme.secondaryText)

                    HStack(spacing: 12) {
                        if let year = viewModel.album.displayYear {
                            Text(String(year))
                        }
                        if let count = viewModel.album.trackCount ?? (viewModel.tracks.isEmpty ? nil : viewModel.tracks.count) {
                            Text("\(count) tracks")
                        }
                        Text(sides.count > 1 ? "2 sides" : "1 side")
                        if viewModel.album.isMetadataPending {
                            Label("Fetching…", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(VinylTheme.tertiaryText)

                    if !viewModel.album.displayGenres.isEmpty {
                        Text(viewModel.album.displayGenres.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(VinylTheme.secondaryText)
                    }

                    if let description = viewModel.album.description?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(VinylTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                }

                playbackActions(sides: sides, sideBStart: sideBStart)

                if let error = viewModel.errorMessage {
                    ErrorBanner(message: error)
                }

                if viewModel.isLoading {
                    ProgressView()
                        .tint(VinylTheme.champagne)
                        .frame(maxWidth: .infinity)
                } else if viewModel.tracks.isEmpty {
                    ContentUnavailableView(
                        "No Tracks",
                        systemImage: "opticaldisc",
                        description: Text("This album has no playable sides yet.")
                    )
                    .foregroundStyle(VinylTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                } else {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(sides) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.side.title)
                                    .font(.caption.weight(.semibold))
                                    .tracking(2)
                                    .foregroundStyle(artworkAccent)
                                    .padding(.top, 4)
                                    .padding(.bottom, 4)

                                ForEach(group.entries) { entry in
                                    let isCurrent = playerState.currentTrack?.id == entry.track.id
                                    Button {
                                        playerService.play(
                                            tracks: viewModel.tracks,
                                            startAt: entry.index.globalIndex,
                                            shuffled: false
                                        )
                                        playerService.presentNowPlaying()
                                    } label: {
                                        VinylTrackRow(
                                            label: entry.index.label,
                                            title: entry.track.title,
                                            duration: entry.track.duration,
                                            isCurrent: isCurrent,
                                            isActivelyPlaying: isCurrent && playerState.isPlaying,
                                            horizontalPadding: 0
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, VinylTheme.screenPadding)
            .padding(.bottom, 32)
        }
        .background { albumAtmosphere }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(VinylTheme.void, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task(id: viewModel.album.id) {
            await viewModel.load()
            await refreshAccent()
        }
        .onChange(of: viewModel.album.coverURL) { _, _ in
            Task { await refreshAccent() }
        }
        .onChange(of: viewModel.album.hasCover) { _, _ in
            Task { await refreshAccent() }
        }
        .onDisappear {
            viewModel.stopPolling()
        }
    }

    @ViewBuilder
    private func playbackActions(sides: [VinylSideGroup], sideBStart: Int?) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    playerService.play(tracks: viewModel.tracks, startAt: 0, shuffled: false)
                    playerService.presentNowPlaying()
                } label: {
                    Label("Play Side A", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(.plain)
                .foregroundStyle(VinylTheme.void)
                .background(artworkAccent, in: Capsule())
                .disabled(viewModel.tracks.isEmpty)

                if let sideBStart {
                    Button {
                        playerService.play(tracks: viewModel.tracks, startAt: sideBStart, shuffled: false)
                        playerService.presentNowPlaying()
                    } label: {
                        Label("Play Side B", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(artworkAccent)
                    .background(
                        Capsule()
                            .strokeBorder(artworkAccent.opacity(0.5), lineWidth: 1)
                    )
                    .disabled(viewModel.tracks.isEmpty)
                } else {
                    Button {
                        playerService.play(tracks: viewModel.tracks, startAt: 0, shuffled: true)
                        playerService.presentNowPlaying()
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(artworkAccent)
                    .background(
                        Capsule()
                            .strokeBorder(artworkAccent.opacity(0.5), lineWidth: 1)
                    )
                    .disabled(viewModel.tracks.isEmpty)
                }
            }

            if sideBStart != nil {
                Button {
                    playerService.play(tracks: viewModel.tracks, startAt: 0, shuffled: true)
                    playerService.presentNowPlaying()
                } label: {
                    Label("Shuffle Album", systemImage: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .buttonStyle(.plain)
                .foregroundStyle(artworkAccent)
                .background(
                    Capsule()
                        .strokeBorder(artworkAccent.opacity(0.35), lineWidth: 1)
                )
                .disabled(viewModel.tracks.isEmpty)
            }
        }
    }

    private var albumAtmosphere: some View {
        ZStack {
            VinylTheme.void
            RadialGradient(
                colors: [
                    artworkAccent.opacity(0.16),
                    VinylTheme.void.opacity(0)
                ],
                center: UnitPoint(x: 0.5, y: 0.08),
                startRadius: 20,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: viewModel.album.id)
    }

    private func refreshAccent() async {
        let image = await imageLoader.image(
            forAlbumID: viewModel.album.id,
            coverPath: viewModel.album.coverURL,
            maxPixelSize: 64
        )
        artworkAccent = ArtworkAccent.color(from: image)
    }
}

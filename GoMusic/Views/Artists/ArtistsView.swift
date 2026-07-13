import SwiftUI

struct ArtistsView: View {
    @Bindable var viewModel: ArtistsViewModel

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.artists.isEmpty {
                    ProgressView("Loading artists…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.artists.isEmpty {
                    ContentUnavailableView.search(text: viewModel.searchText)
                } else {
                    List {
                        if let error = viewModel.errorMessage {
                            Section { ErrorBanner(message: error) }
                        }

                        Section {
                            ForEach(viewModel.artists) { artist in
                                NavigationLink {
                                    ArtistAlbumsView(artist: artist)
                                } label: {
                                    ArtistRowView(artist: artist)
                                }
                                .task {
                                    await viewModel.loadMoreIfNeeded(currentItem: artist)
                                }
                            }
                        }

                        if viewModel.isLoadingMore {
                            Section { LoadMoreProgressView() }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Artists")
            .searchable(text: $viewModel.searchText, prompt: "Search artists")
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
}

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
                ProgressView("Loading albums…")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let error = viewModel.errorMessage {
                            ErrorBanner(message: error)
                        }

                        Button {
                            Task { await viewModel.startArtistRadio(playerService: playerService) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 28)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(viewModel.artist.name) Radio")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Play shuffled tracks by this artist")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if viewModel.isStartingArtistRadio {
                                    ProgressView()
                                } else if viewModel.isArtistRadioActive(playerState: playerState), playerState.isPlaying {
                                    Image(systemName: "waveform")
                                        .foregroundStyle(Color.accentColor)
                                        .symbolEffect(.variableColor.iterative, options: .repeating)
                                } else if viewModel.isArtistRadioActive(playerState: playerState) {
                                    Image(systemName: "pause.fill")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        if viewModel.albums.isEmpty {
                            ContentUnavailableView(
                                "No Albums",
                                systemImage: "square.stack",
                                description: Text("This artist has no albums yet.")
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        } else {
                            LazyVGrid(columns: columns, spacing: 20) {
                                ForEach(viewModel.albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(album: album)
                                    } label: {
                                        AlbumGridItem(album: album)
                                    }
                                    .buttonStyle(.plain)
                                    .task {
                                        await viewModel.loadMoreIfNeeded(currentItem: album)
                                    }
                                }

                                if viewModel.isLoadingMore {
                                    LoadMoreProgressView()
                                        .gridCellColumns(2)
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle(viewModel.artist.name)
        .navigationBarTitleDisplayMode(.large)
        .task {
            await viewModel.load()
        }
    }
}

import SwiftUI

struct SearchView: View {
    @Bindable var viewModel: SearchViewModel
    let playerService: PlayerService

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "Search Your Library",
                        systemImage: "magnifyingglass",
                        description: Text("Find artists, albums, and tracks.")
                    )
                } else if viewModel.isSearching, !viewModel.hasSearched {
                    ProgressView("Searching…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.isEmptyResult {
                    ContentUnavailableView.search(text: viewModel.searchText)
                } else {
                    List {
                        if let error = viewModel.errorMessage {
                            Section { ErrorBanner(message: error) }
                        }

                        if !viewModel.artists.isEmpty {
                            Section("Artists") {
                                ForEach(viewModel.artists) { artist in
                                    NavigationLink {
                                        ArtistAlbumsView(artist: artist)
                                    } label: {
                                        ArtistRowView(artist: artist)
                                    }
                                }
                            }
                        }

                        if !viewModel.albums.isEmpty {
                            Section("Albums") {
                                ForEach(viewModel.albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(album: album)
                                    } label: {
                                        SearchAlbumRow(album: album)
                                    }
                                }
                            }
                        }

                        if !viewModel.tracks.isEmpty {
                            Section("Tracks") {
                                ForEach(Array(viewModel.tracks.enumerated()), id: \.element.id) { index, track in
                                    Button {
                                        playerService.play(
                                            tracks: viewModel.tracks,
                                            startAt: index,
                                            shuffled: false
                                        )
                                    } label: {
                                        TrackRowView(track: track)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Play Similar") {
                                            Task {
                                                await playerService.startSimilarRadio(
                                                    seedTrackID: track.id,
                                                    title: "Similar to \(track.title)"
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Search")
            .searchable(text: $viewModel.searchText, prompt: "Artists, albums, tracks")
            .onChange(of: viewModel.searchText) { _, _ in
                viewModel.onSearchTextChanged()
            }
        }
        .environment(playerService.state)
    }
}

private struct SearchAlbumRow: View {
    let album: Album

    var body: some View {
        HStack(spacing: 12) {
            AlbumCoverImage(album: album, cornerRadius: 8)
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                Text(album.title)
                    .font(.body)
                    .lineLimit(2)
                Text(album.artistName ?? "Unknown Artist")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

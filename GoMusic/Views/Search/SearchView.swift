import SwiftUI

struct SearchView: View {
    @Bindable var viewModel: SearchViewModel
    let playerService: PlayerService

    @FocusState private var isSearchFieldFocused: Bool

    private let suggestions = ["Rock", "Jazz", "Electronic", "Classical", "Ambient", "Metal"]

    private var trimmedQuery: String {
        viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                    .padding(.horizontal, VinylTheme.screenPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 12)

                Group {
                    if trimmedQuery.isEmpty {
                        emptyState
                    } else if viewModel.isSearching, !viewModel.hasSearched {
                        ProgressView("Searching…")
                            .tint(VinylTheme.champagne)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if viewModel.isEmptyResult {
                        ContentUnavailableView.search(text: viewModel.searchText)
                            .foregroundStyle(VinylTheme.secondaryText)
                    } else {
                        resultsList
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(VinylTheme.void.ignoresSafeArea())
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(VinylTheme.void, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .environment(playerService.state)
        .preferredColorScheme(.dark)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .foregroundStyle(VinylTheme.secondaryText)

            TextField("Artists, albums, tracks", text: $viewModel.searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isSearchFieldFocused)
                .submitLabel(.search)
                .foregroundStyle(VinylTheme.primaryText)
                .onChange(of: viewModel.searchText) { _, _ in
                    viewModel.onSearchTextChanged()
                }
                .onSubmit {
                    Task { await viewModel.performSearch() }
                }

            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                    viewModel.onSearchTextChanged()
                    isSearchFieldFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(VinylTheme.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(VinylTheme.elevated)
        )
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 28) {
                ContentUnavailableView(
                    "Search Your Library",
                    systemImage: "magnifyingglass",
                    description: Text("Find artists, albums, and tracks.")
                )
                .foregroundStyle(VinylTheme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 220)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Try searching for")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(VinylTheme.secondaryText)

                    SuggestionChips(suggestions: suggestions) { suggestion in
                        viewModel.searchText = suggestion
                        isSearchFieldFocused = false
                        viewModel.onSearchTextChanged()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, VinylTheme.screenPadding)
            }
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var resultsList: some View {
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
                            playerService.presentNowPlaying()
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
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Simple wrapping row of suggestion chips without an external layout dependency.
private struct SuggestionChips: View {
    let suggestions: [String]
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { suggestion in
                        Button {
                            onSelect(suggestion)
                        } label: {
                            Text(suggestion)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(VinylTheme.primaryText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(VinylTheme.elevated)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Fixed 3-per-row wrap — enough for the small suggestion set.
    private var rows: [[String]] {
        stride(from: 0, to: suggestions.count, by: 3).map { start in
            Array(suggestions[start..<min(start + 3, suggestions.count)])
        }
    }
}

private struct SearchAlbumRow: View {
    let album: Album

    var body: some View {
        HStack(spacing: 12) {
            AlbumCoverImage(album: album, cornerRadius: 4)
                .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 4) {
                Text(album.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(VinylTheme.primaryText)
                    .lineLimit(2)
                Text(album.artistName ?? "Unknown Artist")
                    .font(.caption)
                    .foregroundStyle(VinylTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

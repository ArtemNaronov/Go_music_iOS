import SwiftUI

struct AlbumDetailView: View {
    let album: Album

    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        AlbumDetailContainerView(
            album: album,
            musicRepository: dependencies.musicRepository,
            playerService: dependencies.playerService
        )
    }
}

private struct AlbumDetailContainerView: View {
    @State private var viewModel: AlbumDetailViewModel
    private let playerService: PlayerService

    init(album: Album, musicRepository: MusicRepository, playerService: PlayerService) {
        _viewModel = State(initialValue: AlbumDetailViewModel(
            album: album,
            musicRepository: musicRepository
        ))
        self.playerService = playerService
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                AlbumCoverImage(album: viewModel.album, cornerRadius: 12, maxPixelSize: 640)
                    .frame(maxWidth: 280)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 8) {
                    Text(viewModel.album.title)
                        .font(.title.bold())
                        .multilineTextAlignment(.leading)

                    Text(viewModel.album.artistName ?? "Unknown Artist")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        if let year = viewModel.album.displayYear {
                            Text(String(year))
                        }
                        if let count = viewModel.album.trackCount {
                            Text("\(count) tracks")
                        }
                        if viewModel.album.isMetadataPending {
                            Label("Fetching metadata…", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    if !viewModel.album.displayGenres.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(viewModel.album.displayGenres, id: \.self) { genre in
                                    Text(genre)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }

                    if let description = viewModel.album.description?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        playerService.play(tracks: viewModel.tracks, startAt: 0, shuffled: false)
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.tracks.isEmpty)

                    Button {
                        playerService.play(tracks: viewModel.tracks, startAt: 0, shuffled: true)
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.tracks.isEmpty)
                }

                if let error = viewModel.errorMessage {
                    ErrorBanner(message: error)
                }

                if viewModel.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(viewModel.tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                playerService.play(tracks: viewModel.tracks, startAt: index, shuffled: false)
                            } label: {
                                TrackRowView(track: track, showAlbum: false)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)

                            Divider()
                        }
                    }
                }
            }
            .padding()
        }
        .environment(playerService.state)
        .navigationTitle(viewModel.album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.load()
        }
        .onDisappear {
            viewModel.stopPolling()
        }
    }
}

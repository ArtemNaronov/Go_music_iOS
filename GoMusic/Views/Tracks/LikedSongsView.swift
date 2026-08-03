import SwiftUI

struct LikedSongsView: View {
    @Bindable var viewModel: LikedSongsViewModel

    var body: some View {
        @Bindable var likedLibrary = viewModel.likedLibrary
        @Bindable var reachability = viewModel.reachability
        let visibleTracks = viewModel.visibleTracks
        let isOnline = reachability.isOnline

        List {
            Section {
                header(isOnline: isOnline)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if visibleTracks.isEmpty {
                Section {
                    emptyState(isOnline: isOnline)
                        .listRowInsets(EdgeInsets(top: 40, leading: 20, bottom: 40, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    actions(isOnline: isOnline, missingCount: viewModel.missingDownloadCount)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 12, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section {
                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                        LikedSongRow(
                            track: track,
                            index: index + 1,
                            isDownloaded: likedLibrary.downloadedIDs.contains(track.id),
                            isDownloading: likedLibrary.downloadingIDs.contains(track.id),
                            showsDownloadButton: isOnline && !likedLibrary.downloadedIDs.contains(track.id),
                            onPlay: { viewModel.play(track) },
                            onDownload: {
                                Task { await viewModel.download(track) }
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(VinylTheme.elevated)
                        .contextMenu {
                            if isOnline, !likedLibrary.downloadedIDs.contains(track.id) {
                                Button {
                                    Task { await viewModel.download(track) }
                                } label: {
                                    Label("Download", systemImage: "arrow.down.circle")
                                }
                            }

                            Button(role: .destructive) {
                                Task { await viewModel.unlike(track) }
                            } label: {
                                Label("Remove from Liked", systemImage: "heart.slash")
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                Task { await viewModel.unlike(track) }
                            } label: {
                                Label("Unlike", systemImage: "heart.slash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(VinylTheme.void.ignoresSafeArea())
        .navigationTitle("Liked Songs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(VinylTheme.void, for: .navigationBar)
        .toolbar {
            if isOnline, viewModel.missingDownloadCount > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await viewModel.downloadAllMissing() }
                    } label: {
                        if likedLibrary.isDownloadingAll {
                            ProgressView()
                                .tint(VinylTheme.champagne)
                        } else {
                            Image(systemName: "arrow.down.circle")
                                .foregroundStyle(VinylTheme.champagne)
                        }
                    }
                    .disabled(likedLibrary.isDownloadingAll)
                    .accessibilityLabel("Download all")
                }
            }
        }
        .task {
            await viewModel.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: AppNotification.likedTracksDidChange)) { _ in
            Task { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
    }

    private func header(isOnline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Liked Songs")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(VinylTheme.primaryText)

            Text(viewModel.subtitle)
                .font(.subheadline)
                .foregroundStyle(VinylTheme.secondaryText)

            if !isOnline {
                Label("Offline — showing downloads only", systemImage: "wifi.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(VinylTheme.champagne)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actions(isOnline: Bool, missingCount: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                viewModel.playAll(shuffled: false)
            } label: {
                Label("Play", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(VinylTheme.champagne)
            .foregroundStyle(VinylTheme.void)

            Button {
                viewModel.playAll(shuffled: true)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(VinylTheme.champagne)

            if isOnline, missingCount > 0 {
                Button {
                    Task { await viewModel.downloadAllMissing() }
                } label: {
                    if viewModel.likedLibrary.isDownloadingAll {
                        ProgressView()
                            .tint(VinylTheme.champagne)
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("Download", systemImage: "arrow.down.circle")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .tint(VinylTheme.champagne)
                .disabled(viewModel.likedLibrary.isDownloadingAll)
            }
        }
    }

    private func emptyState(isOnline: Bool) -> some View {
        ContentUnavailableView {
            Label(
                isOnline ? "No Liked Songs" : "Nothing Downloaded",
                systemImage: isOnline ? "heart" : "arrow.down.circle"
            )
        } description: {
            Text(
                isOnline
                    ? "Double-tap the disc or tap the heart while a track is playing."
                    : "Connect to the network to see liked songs and download them for offline."
            )
        }
        .foregroundStyle(VinylTheme.secondaryText)
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

private struct LikedSongRow: View {
    let track: Track
    let index: Int
    let isDownloaded: Bool
    let isDownloading: Bool
    let showsDownloadButton: Bool
    let onPlay: () -> Void
    let onDownload: () -> Void

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                CachedCoverImage(
                    trackID: track.id,
                    hasCover: track.hasCover == true,
                    maxPixelSize: 120,
                    cornerRadius: 4
                )
                .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(VinylTheme.primaryText)
                        .lineLimit(1)

                    Text(track.artistName ?? "Unknown Artist")
                        .font(.caption)
                        .foregroundStyle(VinylTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if isDownloading {
                    ProgressView()
                        .tint(VinylTheme.champagne)
                        .scaleEffect(0.85)
                } else if isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.body)
                        .foregroundStyle(VinylTheme.champagneSoft)
                        .accessibilityLabel("Downloaded")
                } else if showsDownloadButton {
                    Button(action: onDownload) {
                        Image(systemName: "arrow.down.circle")
                            .font(.title3)
                            .foregroundStyle(VinylTheme.champagne)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Download")
                }

                if let duration = track.duration {
                    Text(DurationFormatter.string(from: duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(VinylTheme.tertiaryText)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

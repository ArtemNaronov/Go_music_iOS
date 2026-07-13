import SwiftUI

struct CachedCoverImage: View {
    let trackID: String?
    var hasCover: Bool = false
    var maxPixelSize: CGFloat = 256
    var cornerRadius: CGFloat = 8

    @Environment(AppDependencies.self) private var dependencies
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: taskID) {
            await loadImage()
        }
    }

    private var taskID: String {
        "\(trackID ?? "")-\(hasCover)-\(Int(maxPixelSize))"
    }

    private func loadImage() async {
        guard hasCover, let trackID, !trackID.isEmpty else {
            image = nil
            return
        }
        let loaded = await dependencies.imageLoader.image(
            forTrackID: trackID,
            maxPixelSize: maxPixelSize
        )
        guard !Task.isCancelled else { return }
        image = loaded
    }
}

struct TrackRowView: View {
    let track: Track
    var showAlbum = true

    var body: some View {
        HStack(spacing: 12) {
            CachedCoverImage(
                trackID: track.id,
                hasCover: track.hasCover == true,
                maxPixelSize: 128,
                cornerRadius: 6
            )
            .frame(width: 44, height: 44)
            .overlay {
                NowPlayingTrackChrome(trackID: track.id, style: .border)
            }

            VStack(alignment: .leading, spacing: 2) {
                NowPlayingTrackTitle(track: track)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            NowPlayingTrackTrailing(track: track)
        }
        .background {
            NowPlayingTrackChrome(trackID: track.id, style: .background)
        }
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        if showAlbum, let album = track.albumTitle, !album.isEmpty {
            return "\(track.artistName ?? "Unknown Artist") · \(album)"
        }
        return track.artistName ?? "Unknown Artist"
    }
}

/// Узкая подписка на PlayerState — только currentTrack.id / isPlaying, без currentTime.
private struct NowPlayingTrackTitle: View {
    let track: Track
    @Environment(PlayerState.self) private var playerState

    private var isNowPlaying: Bool {
        playerState.currentTrack?.id == track.id
    }

    var body: some View {
        Text(track.title)
            .font(.body)
            .foregroundStyle(isNowPlaying ? Color.accentColor : Color.primary)
            .lineLimit(1)
            .padding(.vertical, isNowPlaying ? 2 : 0)
    }
}

private struct NowPlayingTrackTrailing: View {
    let track: Track
    @Environment(PlayerState.self) private var playerState

    private var isNowPlaying: Bool {
        playerState.currentTrack?.id == track.id
    }

    var body: some View {
        if isNowPlaying, playerState.isPlaying {
            Image(systemName: "waveform")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.variableColor.iterative, options: .repeating)
                .frame(width: 44, alignment: .trailing)
        } else if isNowPlaying {
            Image(systemName: "pause.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        } else {
            Text(DurationFormatter.string(from: track.duration))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct NowPlayingTrackChrome: View {
    enum Style {
        case border
        case background
    }

    let trackID: String
    let style: Style
    @Environment(PlayerState.self) private var playerState

    private var isNowPlaying: Bool {
        playerState.currentTrack?.id == trackID
    }

    var body: some View {
        switch style {
        case .border:
            if isNowPlaying {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        case .background:
            if isNowPlaying {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            }
        }
    }
}

struct ArtistRowView: View {
    let artist: Artist

    var body: some View {
        HStack {
            Image(systemName: "person.circle.fill")
                .font(.title)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                    .font(.body)
                if let count = artist.albumCount {
                    Text("\(count) albums")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

struct AlbumGridItem: View {
    private enum Layout {
        static let titleHeight: CGFloat = 40
        static let artistHeight: CGFloat = 16
        static let trackCountHeight: CGFloat = 14
    }

    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AlbumCoverImage(album: album, cornerRadius: 10)
                .frame(maxWidth: .infinity)

            Text(album.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: Layout.titleHeight, alignment: .topLeading)

                Text(album.artistName ?? "Unknown Artist")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: Layout.artistHeight, alignment: .leading)

            if !album.displayGenres.isEmpty {
                Text(album.displayGenres.prefix(2).joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            } else {
                Text(album.trackCount.map { "\($0) tracks" } ?? "")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: Layout.trackCountHeight, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct AlbumCoverImage: View {
    let album: Album
    var cornerRadius: CGFloat = 8
    var maxPixelSize: CGFloat = 300

    @Environment(AppDependencies.self) private var dependencies
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else if album.isMetadataPending {
                        ZStack {
                            Color.secondary.opacity(0.12)
                            ProgressView()
                        }
                    } else {
                        ZStack {
                            Color.secondary.opacity(0.15)
                            Image(systemName: "music.note")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: coverTaskID) {
                await loadCover()
            }
    }

    private var coverTaskID: String {
        "\(album.id)-\(album.hasCover == true)-\(album.coverURL ?? "")-\(album.metadataStatusRaw ?? "")-\(Int(maxPixelSize))"
    }

    private func loadCover() async {
        guard album.hasCover == true || album.coverURL != nil else {
            image = nil
            return
        }
        image = await dependencies.imageLoader.image(
            forAlbumID: album.id,
            coverPath: album.coverURL,
            maxPixelSize: maxPixelSize
        )
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }
}

struct LoadMoreProgressView: View {
    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .padding()
    }
}

import SwiftUI

struct MiniPlayerView: View {
    let playerService: PlayerService

    @Environment(PlayerState.self) private var playerState

    var body: some View {
        if let track = playerState.currentTrack {
            VStack(spacing: 0) {
                if let error = playerState.playbackError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                }

                Divider()

                HStack(spacing: 12) {
                    Button {
                        playerService.presentNowPlaying()
                    } label: {
                        HStack(spacing: 12) {
                            PlayerArtworkView(cornerRadius: 6)
                                .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                MiniPlayerSubtitleView(artistName: track.artistName ?? "Unknown Artist")
                            }

                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    MiniPlayerTransportControls(playerService: playerService)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(.bar)
        }
    }
}

private struct MiniPlayerSubtitleView: View {
    let artistName: String
    @Environment(PlayerState.self) private var playerState

    var body: some View {
        Text(playerState.isLoading ? "Downloading…" : artistName)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private struct MiniPlayerTransportControls: View {
    let playerService: PlayerService
    @Environment(PlayerState.self) private var playerState

    var body: some View {
        HStack(spacing: 12) {
            Button {
                playerService.togglePlayPause()
            } label: {
                Image(systemName: playerState.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Button {
                playerService.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.title3)
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
        }
    }
}

struct NowPlayingView: View {
    let playerService: PlayerService

    @Environment(PlayerState.self) private var playerState

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                if let track = playerState.currentTrack {
                    PlayerArtworkView(cornerRadius: 12)
                        .frame(maxWidth: 320)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(.top, 24)

                    NowPlayingMetadataView(track: track)
                    NowPlayingProgressView(playerService: playerService)
                    NowPlayingLoadingView()
                    NowPlayingErrorView()
                    NowPlayingControlsView(playerService: playerService)
                        .padding(.bottom, 16)
                } else {
                    ContentUnavailableView("Nothing Playing", systemImage: "music.note")
                }

                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        playerService.dismissNowPlaying()
                    }
                }
            }
        }
    }
}

private struct NowPlayingMetadataView: View {
    let track: Track

    var body: some View {
        VStack(spacing: 6) {
            Text(track.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(track.artistName ?? "Unknown Artist")
                .font(.title3)
                .foregroundStyle(.secondary)
            if let album = track.albumTitle {
                Text(album)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal)
    }
}

private struct NowPlayingProgressView: View {
    let playerService: PlayerService
    @Environment(PlayerState.self) private var playerState
    @State private var isSeeking = false
    @State private var seekValue: Double = 0

    private var duration: Double {
        playerState.duration.isFinite && playerState.duration > 0 ? playerState.duration : 1
    }

    private var displayValue: Double {
        isSeeking ? seekValue : min(max(playerState.currentTime, 0), duration)
    }

    var body: some View {
        VStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { displayValue },
                    set: { seekValue = $0 }
                ),
                in: 0...duration,
                onEditingChanged: { editing in
                    if editing {
                        isSeeking = true
                        seekValue = min(max(playerState.currentTime, 0), duration)
                    } else {
                        playerService.seek(to: seekValue)
                        isSeeking = false
                    }
                }
            )
            .disabled(playerState.duration <= 0)

            HStack {
                Text(DurationFormatter.string(from: displayValue))
                Spacer()
                Text(DurationFormatter.string(from: playerState.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }
}

private struct NowPlayingLoadingView: View {
    @Environment(PlayerState.self) private var playerState

    var body: some View {
        if playerState.isLoading {
            ProgressView("Downloading…")
        }
    }
}

private struct NowPlayingErrorView: View {
    @Environment(PlayerState.self) private var playerState

    var body: some View {
        if let error = playerState.playbackError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
    }
}

private struct NowPlayingControlsView: View {
    let playerService: PlayerService
    @Environment(PlayerState.self) private var playerState

    var body: some View {
        HStack(spacing: 28) {
            Button { playerService.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(playerState.isShuffled ? Color.accentColor : .secondary)
            }

            Button { playerService.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.title)
            }

            Button { playerService.togglePlayPause() } label: {
                Image(systemName: playerState.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
            }

            Button { playerService.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.title)
            }

            Button { playerService.toggleRepeat() } label: {
                Image(systemName: playerState.repeatMode.systemImage)
                    .foregroundStyle(playerState.repeatMode == .off ? Color.secondary : Color.accentColor)
            }
        }
        .font(.title2)
        .buttonStyle(.plain)
    }
}

/// Только отображает обложку из PlayerState — загрузка в PlayerService, без .task и AppDependencies.
private struct PlayerArtworkView: View {
    var cornerRadius: CGFloat = 8

    @Environment(PlayerState.self) private var playerState

    var body: some View {
        Group {
            if let image = playerState.displayCoverImage {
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
        .animation(nil, value: playerState.coverToken)
    }
}

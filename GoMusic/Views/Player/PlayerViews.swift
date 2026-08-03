import SwiftUI

struct NowPlayingView: View {
    let playerService: PlayerService
    var vinylNamespace: Namespace.ID?

    var body: some View {
        VinylPlayerView(playerService: playerService, vinylNamespace: vinylNamespace)
    }
}

/// Только отображает обложку из PlayerState — загрузка в PlayerService, без .task и AppDependencies.
struct PlayerArtworkView: View {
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

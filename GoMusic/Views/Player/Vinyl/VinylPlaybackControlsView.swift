import SwiftUI

/// Transport — gold play at center; shuffle/repeat de-emphasized.
struct VinylPlaybackControlsView: View {
    let isShuffled: Bool
    let repeatMode: RepeatMode
    let isPlaying: Bool
    var isLiked: Bool = false
    var onShuffle: () -> Void
    var onPrevious: () -> Void
    var onPlayPause: () -> Void
    var onNext: () -> Void
    var onRepeat: () -> Void
    var onLike: (() -> Void)?

    private let accent = VinylTheme.champagne

    var body: some View {
        HStack(spacing: 0) {
            if let onLike {
                controlButton(
                    systemName: isLiked ? "heart.fill" : "heart",
                    isActive: isLiked,
                    action: onLike
                )
                .symbolEffect(.bounce, value: isLiked)
                .frame(maxWidth: .infinity)
            } else {
                controlButton(
                    systemName: "shuffle",
                    isActive: isShuffled,
                    action: onShuffle
                )
                .frame(maxWidth: .infinity)
            }

            controlButton(systemName: "backward.fill", size: 22, action: onPrevious)
                .frame(maxWidth: .infinity)

            Button(action: onPlayPause) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(VinylTheme.void)
                    .offset(x: isPlaying ? 0 : 1)
                    .frame(width: 76, height: 76)
                    .contentTransition(.symbolEffect(.replace))
                    .background {
                        Circle()
                            .fill(accent)
                            .shadow(color: accent.opacity(0.35), radius: 16, y: 4)
                    }
            }
            .buttonStyle(VinylControlButtonStyle())
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            .frame(maxWidth: .infinity)

            controlButton(systemName: "forward.fill", size: 22, action: onNext)
                .frame(maxWidth: .infinity)

            Menu {
                Button {
                    onShuffle()
                } label: {
                    Label(
                        isShuffled ? "Shuffle On" : "Shuffle Off",
                        systemImage: "shuffle"
                    )
                }
                Button {
                    onRepeat()
                } label: {
                    Label(repeatMode.menuTitle, systemImage: repeatMode.systemImage)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
    }

    private func controlButton(
        systemName: String,
        size: CGFloat = 18,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isActive ? accent : .white.opacity(0.72))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(VinylControlButtonStyle())
    }
}

private extension RepeatMode {
    var menuTitle: String {
        switch self {
        case .off: "Repeat Off"
        case .all: "Repeat All"
        case .one: "Repeat One"
        }
    }
}

private struct VinylControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

#Preview {
    VinylPlaybackControlsView(
        isShuffled: true,
        repeatMode: .all,
        isPlaying: true,
        isLiked: true,
        onShuffle: {},
        onPrevious: {},
        onPlayPause: {},
        onNext: {},
        onRepeat: {},
        onLike: {}
    )
    .padding()
    .background(Color.black)
}

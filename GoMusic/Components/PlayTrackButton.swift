import SwiftUI

/// Кнопка воспроизведения — PlayerService передаётся явно, без environment.
struct PlayTrackButton<Label: View>: View {
    let track: Track
    var queue: [Track]?
    let playerService: PlayerService
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            if let queue, let index = queue.firstIndex(of: track) {
                playerService.play(tracks: queue, startAt: index, shuffled: false)
            } else {
                playerService.play(track: track)
            }
        } label: {
            label()
        }
        .buttonStyle(.plain)
    }
}

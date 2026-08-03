import SwiftUI

/// Quiet lyrics surface — no karaoke chrome.
struct VinylLyricsView: View {
    let title: String
    let artist: String?

    var body: some View {
        VStack(spacing: 24) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            VStack(spacing: 8) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(VinylTheme.primaryText)
                    .multilineTextAlignment(.center)
                if let artist {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(VinylTheme.secondaryText)
                }
            }
            .padding(.horizontal, 28)

            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "text.quote")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(VinylTheme.champagneSoft)
                Text("Lyrics for this side aren’t available yet.")
                    .font(.body)
                    .foregroundStyle(VinylTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)

            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VinylTheme.plinth.ignoresSafeArea())
    }
}

/// Album side panel from the current platter — queue tracks sharing the album.
struct VinylAlbumPanelView: View {
    let albumTitle: String
    let artistName: String?
    let tracks: [Track]
    let currentTrackID: String?
    var onSelect: (Track) -> Void

    var body: some View {
        let groups = VinylSideLayout.groups(for: tracks)

        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 18)

            VStack(spacing: 6) {
                Text(albumTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(VinylTheme.primaryText)
                    .multilineTextAlignment(.center)
                if let artistName {
                    Text(artistName)
                        .font(.subheadline)
                        .foregroundStyle(VinylTheme.secondaryText)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.side.title)
                                .font(.caption.weight(.semibold))
                                .tracking(2)
                                .foregroundStyle(VinylTheme.champagne)
                                .padding(.horizontal, 20)

                            ForEach(group.entries) { entry in
                                Button {
                                    onSelect(entry.track)
                                } label: {
                                    VinylTrackRow(
                                        label: entry.index.label,
                                        title: entry.track.title,
                                        duration: entry.track.duration,
                                        isPlaying: entry.track.id == currentTrackID
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VinylTheme.plinth.ignoresSafeArea())
    }
}

struct VinylTrackRow: View {
    let label: String
    let title: String
    let duration: TimeInterval?
    /// Highlight as the current platter track.
    var isCurrent: Bool = false
    /// When current, show waveform vs paused state.
    var isActivelyPlaying: Bool = false
    /// Horizontal inset — panel uses 20; album detail uses 0 (parent pads).
    var horizontalPadding: CGFloat = 20

    /// Convenience for call sites that only know “this row is live”.
    init(
        label: String,
        title: String,
        duration: TimeInterval?,
        isPlaying: Bool = false,
        horizontalPadding: CGFloat = 20
    ) {
        self.label = label
        self.title = title
        self.duration = duration
        self.isCurrent = isPlaying
        self.isActivelyPlaying = isPlaying
        self.horizontalPadding = horizontalPadding
    }

    init(
        label: String,
        title: String,
        duration: TimeInterval?,
        isCurrent: Bool,
        isActivelyPlaying: Bool,
        horizontalPadding: CGFloat = 20
    ) {
        self.label = label
        self.title = title
        self.duration = duration
        self.isCurrent = isCurrent
        self.isActivelyPlaying = isActivelyPlaying
        self.horizontalPadding = horizontalPadding
    }

    var body: some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.caption.weight(.semibold).monospaced())
                .foregroundStyle(isCurrent ? VinylTheme.champagne : VinylTheme.tertiaryText)
                .frame(width: 36, alignment: .leading)

            Text(title)
                .font(.body.weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? VinylTheme.primaryText : VinylTheme.primaryText.opacity(0.88))
                .lineLimit(1)

            Spacer(minLength: 8)

            if isCurrent, isActivelyPlaying {
                Image(systemName: "waveform")
                    .font(.caption)
                    .foregroundStyle(VinylTheme.champagne)
                    .symbolEffect(.variableColor.iterative, isActive: true)
            } else if isCurrent {
                Image(systemName: "pause.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(VinylTheme.champagne)
            } else if let duration {
                Text(DurationFormatter.string(from: duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(VinylTheme.tertiaryText)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

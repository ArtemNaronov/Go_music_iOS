import SwiftUI

/// Up-swipe deck: the rest of the side, without stealing focus from the platter.
struct VinylQueueView: View {
    let tracks: [Track]
    let currentTrackID: String?
    var onSelect: (Track) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    ContentUnavailableView(
                        "Empty platter",
                        systemImage: "opticaldisc",
                        description: Text("Nothing waiting in the queue.")
                    )
                } else {
                    List {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            Button {
                                onSelect(track)
                            } label: {
                                HStack(spacing: 14) {
                                    Text("\(index + 1)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, alignment: .trailing)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(track.title)
                                            .font(.body.weight(track.id == currentTrackID ? .semibold : .regular))
                                            .foregroundStyle(track.id == currentTrackID ? Color(red: 0.86, green: 0.74, blue: 0.52) : .primary)
                                            .lineLimit(1)
                                        Text(track.artistName ?? "Unknown Artist")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 0)

                                    if track.id == currentTrackID {
                                        Image(systemName: "waveform")
                                            .symbolEffect(.variableColor.iterative, isActive: true)
                                            .foregroundStyle(Color(red: 0.86, green: 0.74, blue: 0.52))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Color(red: 0.06, green: 0.06, blue: 0.07))
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }
}

#Preview {
    VinylQueueView(
        tracks: [],
        currentTrackID: nil,
        onSelect: { _ in }
    )
}

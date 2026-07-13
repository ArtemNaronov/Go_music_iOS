import SwiftUI

struct StationsView: View {
    @Bindable var viewModel: StationsViewModel
    let playerService: PlayerService

    @Environment(PlayerState.self) private var playerState

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.stations.isEmpty {
                    ProgressView("Loading stations…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.stations.isEmpty {
                    ContentUnavailableView {
                        Label("No Stations", systemImage: "antenna.radiowaves.left.and.right")
                    } description: {
                        if let error = viewModel.errorMessage {
                            Text(error)
                        } else {
                            Text("Stations will appear when your library has tagged music.")
                        }
                    }
                } else {
                    List {
                        if let error = viewModel.errorMessage {
                            Section { ErrorBanner(message: error) }
                        }

                        Section {
                            ForEach(viewModel.stations) { station in
                                StationRowView(
                                    station: station,
                                    isActive: viewModel.isActiveStation(station, playerState: playerState),
                                    isPlaying: viewModel.isActiveStation(station, playerState: playerState) && playerState.isPlaying,
                                    isStarting: viewModel.startingStationID == station.id
                                ) {
                                    Task { await viewModel.playStation(station) }
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Stations")
            .refreshable {
                await viewModel.load()
            }
            .task {
                await viewModel.load()
            }
        }
    }
}

private struct StationRowView: View {
    let station: Station
    let isActive: Bool
    let isPlaying: Bool
    let isStarting: Bool
    let onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12))
                        .frame(width: 48, height: 48)

                    Image(systemName: iconName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(isActive ? Color.accentColor : .secondary)
                        .symbolEffect(.pulse, options: .repeating, isActive: isPlaying)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(station.title)
                        .font(.body.weight(isActive ? .semibold : .regular))
                        .foregroundStyle(.primary)

                    if let subtitle = station.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 8)

                if isStarting {
                    ProgressView()
                } else if isPlaying {
                    Image(systemName: "waveform")
                        .foregroundStyle(Color.accentColor)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                } else if isActive {
                    Image(systemName: "pause.fill")
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "play.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var iconName: String {
        switch station.kind?.lowercased() {
        case "genre":
            "guitars.fill"
        case "decade":
            "calendar"
        case "all":
            "dot.radiowaves.left.and.right"
        default:
            station.id == "all" ? "dot.radiowaves.left.and.right" : "music.note.list"
        }
    }
}

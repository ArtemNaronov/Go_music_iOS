import SwiftUI

struct HomeView: View {
    @Bindable var viewModel: HomeViewModel
    let playerService: PlayerService

    @Environment(PlayerState.self) private var playerState

    private var isLibraryRadioActive: Bool {
        playerState.isRadioMode
            && playerState.radioKind == .library
            && playerState.hasQueue
    }

    private var isRadioPlaying: Bool {
        isLibraryRadioActive && playerState.isPlaying
    }

    private var canStartRadio: Bool {
        (viewModel.libraryTrackCount ?? 0) > 0 && !viewModel.isStartingRadio
    }

    var body: some View {
        NavigationStack {
            ZStack {
                background

                VStack(spacing: 0) {
                    if let error = viewModel.errorMessage {
                        ErrorBanner(message: error)
                            .padding(.horizontal)
                            .padding(.top, 8)
                    }

                    Spacer()

                    if viewModel.libraryTrackCount == 0, !viewModel.isLoading {
                        ContentUnavailableView(
                            "No Music Yet",
                            systemImage: "music.note",
                            description: Text("Add music to your server library.")
                        )
                    } else {
                        hero
                    }

                    Spacer()
                }
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.load()
            }
            .task {
                await viewModel.load()
            }
        }
    }

    private var background: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            if isLibraryRadioActive {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.accentColor.opacity(0.25), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 220
                        )
                    )
                    .frame(width: 440, height: 440)
                    .offset(y: -80)
                    .blur(radius: 8)
            }

            Circle()
                .fill((isLibraryRadioActive ? Color.accentColor : Color.secondary).opacity(0.08))
                .frame(width: 300, height: 300)
                .offset(x: 120, y: 200)
        }
    }

    private var hero: some View {
        VStack(spacing: 20) {
            Button {
                Task { await viewModel.startRadio() }
            } label: {
                ZStack {
                    Circle()
                        .fill(circleFill)
                        .frame(width: 160, height: 160)
                        .shadow(
                            color: (isLibraryRadioActive ? Color.accentColor : Color.black).opacity(0.15),
                            radius: isLibraryRadioActive ? 20 : 10,
                            y: 8
                        )

                    if viewModel.isStartingRadio || (playerState.isLoading && !isLibraryRadioActive) {
                        ProgressView()
                            .controlSize(.large)
                            .tint(isLibraryRadioActive ? Color.accentColor : .secondary)
                    } else if isRadioPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 52, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .symbolEffect(.variableColor.iterative, options: .repeating)
                    } else {
                        Image(systemName: isLibraryRadioActive ? "pause.fill" : "play.fill")
                            .font(.system(size: 52, weight: .semibold))
                            .foregroundStyle(isLibraryRadioActive ? Color.accentColor : Color.secondary)
                            .offset(x: isLibraryRadioActive ? 0 : 3)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(!canStartRadio)
            .opacity(canStartRadio ? 1 : 0.45)
            .overlay {
                if viewModel.isLoading, viewModel.libraryTrackCount == nil {
                    ProgressView()
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel(isLibraryRadioActive ? (isRadioPlaying ? "Pause radio" : "Resume radio") : "Play radio")

            VStack(spacing: 8) {
                Text(isLibraryRadioActive ? (playerState.radioTitle ?? "Go Radio") : "Go Radio")
                    .font(.largeTitle.bold())

                Text(heroSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                if let count = viewModel.libraryTrackCount, count > 0 {
                    Text("\(count.formatted()) tracks available")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal)
    }

    private var circleFill: LinearGradient {
        if isLibraryRadioActive {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.35),
                    Color.accentColor.opacity(0.15)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            LinearGradient(
                colors: [
                    Color(.systemGray4),
                    Color(.systemGray5)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var heroSubtitle: String {
        if isLibraryRadioActive {
            isRadioPlaying ? "Tap to pause" : "Tap to resume"
        } else {
            "Tap to play random tracks from your library"
        }
    }
}

import SwiftUI

enum AppShellTab: Hashable, CaseIterable {
    case collection
    case search
    case artists
    case settings

    var title: String {
        switch self {
        case .collection: "Collection"
        case .search: "Search"
        case .artists: "Artists"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .collection: "square.stack.fill"
        case .search: "magnifyingglass"
        case .artists: "person.2.fill"
        case .settings: "gearshape.fill"
        }
    }
}

/// Compact floating dock — owned by the main shell `VStack` so tab content lays out above it.
struct FloatingDockView: View {
    @Binding var selectedTab: AppShellTab
    let playerService: PlayerService
    var vinylNamespace: Namespace.ID
    /// Called for every dock tab tap. Parent decides select vs pop-to-root.
    var onSelectTab: (AppShellTab) -> Void

    @Environment(PlayerState.self) private var playerState

    var body: some View {
        HStack(spacing: 0) {
            dockItem(.collection)
            dockItem(.search)

            DockVinylButton(
                playerService: playerService,
                namespace: vinylNamespace
            )
            .frame(width: 64, height: VinylTheme.dockHeight)

            dockItem(.artists)
            dockItem(.settings)
        }
        .padding(.horizontal, 4)
        .frame(height: VinylTheme.dockHeight)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .fill(VinylTheme.dockFill)
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
        }
        .padding(.horizontal, 12)
        .padding(.top, VinylTheme.dockChromePadding)
        .padding(.bottom, VinylTheme.dockChromePadding)
        // Fill only within the dock bar; bleed into the home-indicator zone.
        .background {
            VinylTheme.void
                .opacity(0.92)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func dockItem(_ tab: AppShellTab) -> some View {
        Button {
            onSelectTab(tab)
            VinylHaptics.selection()
        } label: {
            Image(systemName: tab.systemImage)
                .font(.system(size: 17, weight: .semibold))
                .symbolVariant(selectedTab == tab ? .fill : .none)
                .foregroundStyle(
                    selectedTab == tab
                        ? VinylTheme.champagne
                        : VinylTheme.secondaryText
                )
                .frame(maxWidth: .infinity)
                .frame(height: VinylTheme.dockHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
    }
}

struct DockVinylButton: View {
    let playerService: PlayerService
    var namespace: Namespace.ID

    @Environment(PlayerState.self) private var playerState

    @State private var spinAnchorAngle: Double = 0
    @State private var spinAnchorDate: Date?
    @State private var frozenAngle: Double = 0

    private let degreesPerSecond = 33.333 * 360 / 60

    var body: some View {
        Button {
            if playerState.currentTrack != nil {
                playerService.presentNowPlaying()
                VinylHaptics.soft()
            }
        } label: {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !playerState.isPlaying)) { timeline in
                miniDisc(angle: liveAngle(at: timeline.date))
            }
            .matchedGeometryEffect(
                id: "vinyl.album.cover",
                in: namespace,
                properties: .frame,
                isSource: !playerService.chrome.isNowPlayingPresented
            )
        }
        .buttonStyle(.plain)
        .disabled(playerState.currentTrack == nil)
        .opacity(playerState.currentTrack == nil ? 0.35 : 1)
        .accessibilityLabel("Now Playing")
        .onChange(of: playerState.isPlaying) { _, playing in
            if playing {
                spinAnchorAngle = frozenAngle
                spinAnchorDate = Date()
            } else if let spinAnchorDate {
                frozenAngle = spinAnchorAngle + Date().timeIntervalSince(spinAnchorDate) * degreesPerSecond
                self.spinAnchorDate = nil
            }
        }
        .onAppear {
            if playerState.isPlaying {
                spinAnchorAngle = frozenAngle
                spinAnchorDate = Date()
            }
        }
    }

    private func miniDisc(angle: Double) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.18),
                            Color(white: 0.06),
                            Color.black
                        ],
                        center: .center,
                        startRadius: 2,
                        endRadius: VinylTheme.miniDiscSize / 2
                    )
                )

            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
                    .padding(CGFloat(i) * 3.5 + 5)
            }

            Group {
                if let image = playerState.displayCoverImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Circle()
                        .fill(VinylTheme.elevated)
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(VinylTheme.tertiaryText)
                }
            }
            .frame(width: VinylTheme.miniDiscSize * 0.38, height: VinylTheme.miniDiscSize * 0.38)
            .clipShape(Circle())

            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: 4, height: 4)
        }
        .frame(width: VinylTheme.miniDiscSize, height: VinylTheme.miniDiscSize)
        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
        .rotationEffect(.degrees(angle))
    }

    private func liveAngle(at date: Date) -> Double {
        if playerState.isPlaying, let spinAnchorDate {
            return spinAnchorAngle + date.timeIntervalSince(spinAnchorDate) * degreesPerSecond
        }
        return frozenAngle
    }
}

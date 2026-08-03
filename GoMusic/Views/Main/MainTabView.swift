import SwiftUI

struct MainTabView: View {
    let onLogout: () -> Void

    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        MainTabContainerView(onLogout: onLogout, dependencies: dependencies)
    }
}

private struct MainTabContainerView: View {
    let onLogout: () -> Void
    private let playerService: PlayerService

    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var vinylNamespace

    @State private var selectedTab: AppShellTab = .collection
    /// Bumped on re-tap of the active tab to recreate its `NavigationStack` at root.
    @State private var tabRootEpoch: [AppShellTab: Int] = [:]
    @State private var homeViewModel: HomeViewModel
    @State private var stationsViewModel: StationsViewModel
    @State private var searchViewModel: SearchViewModel
    @State private var artistsViewModel: ArtistsViewModel
    @State private var settingsViewModel: SettingsViewModel
    @State private var likedSongsViewModel: LikedSongsViewModel

    init(onLogout: @escaping () -> Void, dependencies: AppDependencies) {
        self.onLogout = onLogout
        self.playerService = dependencies.playerService
        let repo = dependencies.musicRepository
        _homeViewModel = State(initialValue: HomeViewModel(
            musicRepository: repo,
            historyStore: dependencies.historyStore,
            playerService: dependencies.playerService
        ))
        _stationsViewModel = State(initialValue: StationsViewModel(
            musicRepository: repo,
            playerService: dependencies.playerService
        ))
        _searchViewModel = State(initialValue: SearchViewModel(musicRepository: repo))
        _artistsViewModel = State(initialValue: ArtistsViewModel(musicRepository: repo))
        _settingsViewModel = State(initialValue: SettingsViewModel(
            settingsRepository: dependencies.settingsRepository,
            musicRepository: repo,
            imageLoader: dependencies.imageLoader,
            streamCacheService: dependencies.streamCacheService
        ))
        _likedSongsViewModel = State(initialValue: LikedSongsViewModel(
            likedLibrary: dependencies.likedLibrary,
            reachability: dependencies.networkReachability,
            playerService: dependencies.playerService
        ))
    }

    private var isPlayerPresented: Bool {
        playerService.chrome.isNowPlayingPresented
    }

    var body: some View {
        ZStack {
            VinylTheme.void
                .ignoresSafeArea()

            // VStack (not safeAreaInset-in-ZStack): inset inside a ZStack overlays
            // content and steals taps from bottom controls.
            VStack(spacing: 0) {
                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(isPlayerPresented ? 0.35 : 1)
                    .allowsHitTesting(!isPlayerPresented)

                FloatingDockView(
                    selectedTab: $selectedTab,
                    playerService: playerService,
                    vinylNamespace: vinylNamespace,
                    onSelectTab: selectTab
                )
                .opacity(isPlayerPresented ? 0 : 1)
                .allowsHitTesting(!isPlayerPresented)
                .accessibilityHidden(isPlayerPresented)
                .animation(VinylTheme.dockSpring, value: isPlayerPresented)
            }

            NowPlayingOverlayHost(
                playerService: playerService,
                vinylNamespace: vinylNamespace
            )
        }
        .environment(playerService.state)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            playerService.handleScenePhase(phase)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .collection:
            HomeView(
                viewModel: homeViewModel,
                playerService: playerService,
                stationsViewModel: stationsViewModel,
                likedSongsViewModel: likedSongsViewModel,
                onOpenSearch: {
                    selectTab(.search)
                },
                onOpenSettings: {
                    selectTab(.settings)
                },
                onOpenArtists: {
                    selectTab(.artists)
                }
            )
            .id(tabRootEpoch[.collection, default: 0])
        case .search:
            SearchView(viewModel: searchViewModel, playerService: playerService)
                .id(tabRootEpoch[.search, default: 0])
        case .artists:
            ArtistsView(viewModel: artistsViewModel)
                .id(tabRootEpoch[.artists, default: 0])
        case .settings:
            SettingsView(viewModel: settingsViewModel, onLogout: onLogout)
                .id(tabRootEpoch[.settings, default: 0])
        }
    }

    private func selectTab(_ tab: AppShellTab) {
        if selectedTab == tab {
            tabRootEpoch[tab, default: 0] += 1
        } else {
            selectedTab = tab
        }
    }
}

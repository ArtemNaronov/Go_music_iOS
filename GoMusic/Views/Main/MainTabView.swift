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
    let dependencies: AppDependencies
    private let playerService: PlayerService

    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var vinylNamespace

    @State private var selectedTab: AppShellTab = .collection
    /// Bumped on re-tap of the active tab to recreate its `NavigationStack` at root.
    @State private var tabRootEpoch: [AppShellTab: Int] = [:]
    @State private var sessionEpoch = 0
    @State private var isShowingAddSource = false
    @State private var homeViewModel: HomeViewModel
    @State private var stationsViewModel: StationsViewModel
    @State private var searchViewModel: SearchViewModel
    @State private var artistsViewModel: ArtistsViewModel
    @State private var settingsViewModel: SettingsViewModel
    @State private var likedSongsViewModel: LikedSongsViewModel

    init(onLogout: @escaping () -> Void, dependencies: AppDependencies) {
        self.onLogout = onLogout
        self.dependencies = dependencies
        self.playerService = dependencies.playerService
        let built = Self.makeViewModels(dependencies: dependencies)
        _homeViewModel = State(initialValue: built.home)
        _stationsViewModel = State(initialValue: built.stations)
        _searchViewModel = State(initialValue: built.search)
        _artistsViewModel = State(initialValue: built.artists)
        _settingsViewModel = State(initialValue: built.settings)
        _likedSongsViewModel = State(initialValue: built.liked)
    }

    private var isPlayerPresented: Bool {
        playerService.chrome.isNowPlayingPresented
    }

    var body: some View {
        ZStack {
            VinylTheme.void
                .ignoresSafeArea()

            VStack(spacing: 0) {
                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(isPlayerPresented ? 0.35 : 1)
                    .allowsHitTesting(!isPlayerPresented)
                    .id(sessionEpoch)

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
        .onReceive(NotificationCenter.default.publisher(for: AppNotification.activeSourceDidChange)) { _ in
            rebuildSession()
        }
        .sheet(isPresented: $isShowingAddSource) {
            AddSourceSheet(dependencies: dependencies) {
                isShowingAddSource = false
                rebuildSession()
            }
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
            SettingsView(
                viewModel: settingsViewModel,
                onLogout: onLogout,
                onAddSource: { isShowingAddSource = true }
            )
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

    private func rebuildSession() {
        let built = Self.makeViewModels(dependencies: dependencies)
        homeViewModel = built.home
        stationsViewModel = built.stations
        searchViewModel = built.search
        artistsViewModel = built.artists
        settingsViewModel = built.settings
        likedSongsViewModel = built.liked
        tabRootEpoch = [:]
        sessionEpoch += 1
    }

    private static func makeViewModels(dependencies: AppDependencies) -> (
        home: HomeViewModel,
        stations: StationsViewModel,
        search: SearchViewModel,
        artists: ArtistsViewModel,
        settings: SettingsViewModel,
        liked: LikedSongsViewModel
    ) {
        let repo = dependencies.musicRepository
        return (
            HomeViewModel(
                musicRepository: repo,
                historyStore: dependencies.historyStore,
                playerService: dependencies.playerService
            ),
            StationsViewModel(
                musicRepository: repo,
                playerService: dependencies.playerService
            ),
            SearchViewModel(musicRepository: repo),
            ArtistsViewModel(musicRepository: repo),
            SettingsViewModel(dependencies: dependencies),
            LikedSongsViewModel(
                likedLibrary: dependencies.likedLibrary,
                reachability: dependencies.networkReachability,
                playerService: dependencies.playerService
            )
        )
    }
}

private struct AddSourceSheet: View {
    let dependencies: AppDependencies
    let onAdded: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: ConnectionSetupViewModel

    init(dependencies: AppDependencies, onAdded: @escaping () -> Void) {
        self.dependencies = dependencies
        self.onAdded = onAdded
        _viewModel = State(initialValue: ConnectionSetupViewModel(dependencies: dependencies, mode: .add))
    }

    var body: some View {
        ConnectionSetupView(viewModel: viewModel) {
            onAdded()
            dismiss()
        }
        .overlay(alignment: .topTrailing) {
            Button("Close") { dismiss() }
                .padding()
        }
    }
}

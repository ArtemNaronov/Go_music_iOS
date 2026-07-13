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

    @State private var homeViewModel: HomeViewModel
    @State private var stationsViewModel: StationsViewModel
    @State private var searchViewModel: SearchViewModel
    @State private var artistsViewModel: ArtistsViewModel
    @State private var settingsViewModel: SettingsViewModel

    init(onLogout: @escaping () -> Void, dependencies: AppDependencies) {
        self.onLogout = onLogout
        self.playerService = dependencies.playerService
        let repo = dependencies.musicRepository
        _homeViewModel = State(initialValue: HomeViewModel(
            musicRepository: repo,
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
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                TabView {
                    HomeView(viewModel: homeViewModel, playerService: playerService)
                        .tabItem { Label("Home", systemImage: "house.fill") }

                    StationsView(viewModel: stationsViewModel, playerService: playerService)
                        .tabItem { Label("Stations", systemImage: "antenna.radiowaves.left.and.right") }

                    SearchView(viewModel: searchViewModel, playerService: playerService)
                        .tabItem { Label("Search", systemImage: "magnifyingglass") }

                    ArtistsView(viewModel: artistsViewModel)
                        .tabItem { Label("Artists", systemImage: "person.2.fill") }

                    SettingsView(viewModel: settingsViewModel, onLogout: onLogout)
                        .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                }

                PlayerChromeView(playerService: playerService)
            }

            NowPlayingSheetHost(playerService: playerService)
        }
        .environment(playerService.state)
        .onChange(of: scenePhase) { _, phase in
            playerService.handleScenePhase(phase)
        }
    }
}

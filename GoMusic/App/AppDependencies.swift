import Foundation
import Observation

/// Composition root — единственное место сборки графа зависимостей.
@Observable
@MainActor
final class AppDependencies {
    let keychainService: KeychainService
    let settingsService: SettingsService
    let settingsRepository: SettingsRepository
    let apiClient: APIClient
    let musicRepository: MusicRepository
    let imageLoader: ImageLoader
    let streamCacheService: StreamCacheService
    let historyStore: LocalHistoryStore
    let likedStore: VinylLikedStore
    let networkReachability: NetworkReachability
    let likedLibrary: LikedLibraryService

    /// Не часть observation graph — иначе каждое обновление плеера перерисовывает всё приложение.
    @ObservationIgnored
    let playerService: PlayerService

    init(
        keychainService: KeychainService = KeychainService(),
        settingsService: SettingsService = SettingsService()
    ) {
        self.keychainService = keychainService
        self.settingsService = settingsService
        self.settingsRepository = SettingsRepository(
            settingsService: settingsService,
            keychainService: keychainService
        )
        let requestBuilder = APIRequestBuilder(settingsRepository: self.settingsRepository)
        self.apiClient = APIClient(
            settingsRepository: self.settingsRepository,
            requestBuilder: requestBuilder,
            session: AppURLSessions.api
        )
        self.historyStore = LocalHistoryStore()
        self.likedStore = VinylLikedStore()
        self.networkReachability = NetworkReachability()
        self.musicRepository = MusicRepository(
            apiClient: self.apiClient,
            historyStore: self.historyStore
        )
        self.imageLoader = ImageLoader(
            requestBuilder: requestBuilder,
            session: AppURLSessions.images
        )
        self.streamCacheService = StreamCacheService(
            session: AppURLSessions.audio,
            maxCacheBytes: 512 * 1024 * 1024
        )
        self.likedLibrary = LikedLibraryService(
            store: self.likedStore,
            streamCache: self.streamCacheService,
            apiClient: self.apiClient,
            musicRepository: self.musicRepository
        )
        self.playerService = PlayerService(
            streamCache: self.streamCacheService,
            imageLoader: self.imageLoader,
            apiClient: self.apiClient,
            musicRepository: self.musicRepository,
            historyStore: self.historyStore,
            reachability: self.networkReachability,
            likedLibrary: self.likedLibrary
        )
    }
}

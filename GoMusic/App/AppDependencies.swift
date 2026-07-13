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
            requestBuilder: requestBuilder
        )
        self.musicRepository = MusicRepository(apiClient: self.apiClient)
        self.imageLoader = ImageLoader(requestBuilder: requestBuilder)
        self.streamCacheService = StreamCacheService()
        self.playerService = PlayerService(
            streamCache: self.streamCacheService,
            imageLoader: self.imageLoader,
            apiClient: self.apiClient,
            musicRepository: self.musicRepository
        )
    }
}

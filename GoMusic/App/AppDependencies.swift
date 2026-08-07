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

    /// Queue / cache identity for the active source (Phase 1 single-active playback).
    private(set) var activeSourceId: UUID?

    /// Не часть observation graph — иначе каждое обновление плеера перерисовывает всё приложение.
    @ObservationIgnored
    let playerService: PlayerService

    init(
        keychainService: KeychainService = KeychainService(),
        settingsService: SettingsService = SettingsService()
    ) {
        self.keychainService = keychainService
        self.settingsService = settingsService
        let settingsRepository = SettingsRepository(
            settingsService: settingsService,
            keychainService: keychainService
        )
        self.settingsRepository = settingsRepository
        self.activeSourceId = settingsRepository.activeSourceId

        let requestBuilder = APIRequestBuilder(settingsRepository: settingsRepository)
        self.apiClient = APIClient(
            settingsRepository: settingsRepository,
            requestBuilder: requestBuilder,
            session: AppURLSessions.api
        )

        let historyStore = LocalHistoryStore {
            settingsRepository.activeSourceId
        }
        let likedStore = VinylLikedStore {
            settingsRepository.activeSourceId
        }
        if let sourceId = settingsRepository.activeSourceId {
            historyStore.migrateLegacyIfNeeded(to: sourceId)
            likedStore.migrateLegacyIfNeeded(to: sourceId)
        }
        self.historyStore = historyStore
        self.likedStore = likedStore
        self.networkReachability = NetworkReachability()
        self.musicRepository = MusicRepository(
            apiClient: self.apiClient,
            historyStore: self.historyStore
        )
        self.imageLoader = ImageLoader(
            requestBuilder: requestBuilder,
            session: AppURLSessions.images,
            cacheNamespaceProvider: {
                settingsRepository.activeSourceId?.uuidString ?? "legacy"
            }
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

        Task { @MainActor in
            await self.streamCacheService.setSourceId(settingsRepository.activeSourceId)
            await self.likedLibrary.refreshLocal()
        }
    }

    @discardableResult
    func setActiveSource(_ sourceId: UUID) async -> Bool {
        guard settingsRepository.setActive(sourceId: sourceId) else { return false }
        await applyActiveSourceChange()
        return true
    }

    /// Upsert from QR/manual connect and activate.
    @discardableResult
    func connect(settings: ConnectionSettings) async throws -> ServerProfile {
        let outcome = try await SourceHandshake.ping(
            baseURL: settings.serverURL,
            token: settings.bearerToken
        )

        var displayName = settings.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if displayName.isEmpty {
            if case .about(let about) = outcome, let name = about.name, !name.isEmpty {
                displayName = name
            } else {
                displayName = settings.serverURL.host() ?? "Server"
            }
        }

        let enriched = ConnectionSettings(
            serverURL: settings.serverURL,
            bearerToken: settings.bearerToken,
            displayName: displayName,
            inviteID: settings.inviteID
        )

        let profile = try settingsRepository.upsert(
            settings: enriched,
            activate: true,
            markReachable: true,
            clearError: true
        )
        await applyActiveSourceChange()
        return profile
    }

    func removeSource(_ sourceId: UUID) async {
        let wasActive = settingsRepository.activeSourceId == sourceId
        historyStore.clear(sourceId: sourceId)
        likedStore.clear(sourceId: sourceId)
        await streamCacheService.removeAllData(for: sourceId)
        _ = settingsRepository.removeSource(sourceId)

        if wasActive {
            if settingsRepository.isConfigured {
                await applyActiveSourceChange()
            } else {
                playerService.stopAndClearSession()
                activeSourceId = nil
                NotificationCenter.default.post(name: AppNotification.activeSourceDidChange, object: nil)
            }
        }
    }

    func removeAllSources() async {
        for profile in settingsRepository.profiles {
            historyStore.clear(sourceId: profile.id)
            likedStore.clear(sourceId: profile.id)
            await streamCacheService.removeAllData(for: profile.id)
        }
        playerService.stopAndClearSession()
        settingsRepository.clear()
        activeSourceId = nil
        NotificationCenter.default.post(name: AppNotification.activeSourceDidChange, object: nil)
    }

    func handleSourceUnauthorized(sourceId: UUID?) {
        let id = sourceId ?? settingsRepository.activeSourceId
        guard let id else { return }
        settingsRepository.profileStore.markError(id, .unauthorized)
        if id == settingsRepository.activeSourceId {
            playerService.stopAndClearSession()
        }
    }

    func pingActiveSource() async {
        guard settingsRepository.activeSourceId != nil else { return }
        do {
            if let about = try await apiClient.pingServer() {
                settingsRepository.markActiveReachable(displayName: about.name)
            } else {
                settingsRepository.markActiveReachable()
            }
        } catch APIError.unauthorized {
            settingsRepository.markActiveUnauthorized()
        } catch {
            settingsRepository.markActiveOffline()
        }
    }

    private func applyActiveSourceChange() async {
        activeSourceId = settingsRepository.activeSourceId
        playerService.stopAndClearSession()
        await musicRepository.invalidateCache()
        await streamCacheService.setSourceId(settingsRepository.activeSourceId)
        await likedLibrary.refreshLocal()
        await pingActiveSource()
        NotificationCenter.default.post(name: AppNotification.activeSourceDidChange, object: nil)
    }
}

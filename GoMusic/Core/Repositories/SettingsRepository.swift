import Foundation

final class SettingsRepository: @unchecked Sendable {
    private var settingsService: SettingsService
    private let keychainService: KeychainService
    let profileStore: ServerProfileStore

    private let lock = NSLock()
    private var cachedActiveToken: String?
    private var cachedActiveSourceId: UUID?

    init(
        settingsService: SettingsService,
        keychainService: KeychainService,
        profileStore: ServerProfileStore = ServerProfileStore()
    ) {
        self.settingsService = settingsService
        self.keychainService = keychainService
        self.profileStore = profileStore

        profileStore.migrateFromLegacyIfNeeded(
            legacyURLString: settingsService.serverURLString,
            legacyToken: keychainService.read(for: KeychainService.legacyBearerTokenKey),
            keychain: keychainService
        )

        // Keep legacy flags in sync for any leftover readers / root routing.
        syncLegacyConfiguredFlag()
        refreshCachedTokenUnlocked()
    }

    var profiles: [ServerProfile] {
        profileStore.profiles.sorted { $0.lastUsedAt > $1.lastUsedAt }
    }

    var activeProfile: ServerProfile? {
        profileStore.activeProfile
    }

    var activeSourceId: UUID? {
        profileStore.activeSourceId
    }

    var serverURL: URL? {
        profileStore.activeProfile?.baseURL
    }

    var bearerToken: String? {
        lock.lock()
        defer { lock.unlock() }
        let activeId = profileStore.activeSourceId
        if cachedActiveSourceId == activeId, let cachedActiveToken {
            return cachedActiveToken
        }
        refreshCachedTokenUnlocked()
        return cachedActiveToken
    }

    var isConfigured: Bool {
        guard let activeSourceId, bearerToken != nil else { return false }
        return profileStore.profile(id: activeSourceId) != nil
    }

    var canRescanActiveSource: Bool {
        guard let token = bearerToken else { return false }
        return !token.hasPrefix("inv_")
    }

    func token(for sourceId: UUID) -> String? {
        keychainService.read(for: KeychainService.bearerTokenKey(for: sourceId))
    }

    func isInviteToken(for sourceId: UUID) -> Bool {
        token(for: sourceId)?.hasPrefix("inv_") == true
    }

    /// Legacy single-server save — upserts and activates.
    func save(settings: ConnectionSettings) throws {
        _ = try upsert(
            settings: settings,
            activate: true,
            markReachable: false,
            clearError: true
        )
    }

    @discardableResult
    func upsert(
        settings: ConnectionSettings,
        activate: Bool,
        markReachable: Bool,
        clearError: Bool
    ) throws -> ServerProfile {
        guard let baseURL = URL.normalizedSource(from: settings.serverURL.absoluteString) else {
            throw APIError.invalidURL
        }

        let preferredName = settings.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let profile = profileStore.upsert(
            baseURL: baseURL,
            displayName: preferredName,
            inviteID: settings.inviteID,
            activate: activate,
            markReachable: markReachable,
            clearError: clearError
        )

        try keychainService.save(
            settings.bearerToken,
            for: KeychainService.bearerTokenKey(for: profile.id)
        )

        settingsService.serverURLString = baseURL.absoluteString
        settingsService.isConfigured = true
        invalidateTokenCache()
        return profile
    }

    @discardableResult
    func setActive(sourceId: UUID) -> Bool {
        guard profileStore.setActive(sourceId) else { return false }
        if let url = profileStore.activeProfile?.baseURL {
            settingsService.serverURLString = url.absoluteString
        }
        settingsService.isConfigured = true
        invalidateTokenCache()
        return true
    }

    @discardableResult
    func removeSource(_ sourceId: UUID) -> ServerProfile? {
        keychainService.delete(for: KeychainService.bearerTokenKey(for: sourceId))
        let removed = profileStore.remove(sourceId)
        if let active = profileStore.activeProfile {
            settingsService.serverURLString = active.baseURL.absoluteString
            settingsService.isConfigured = true
        } else {
            settingsService.clear()
        }
        invalidateTokenCache()
        return removed
    }

    /// Removes every source (full disconnect).
    func clear() {
        for profile in profileStore.profiles {
            keychainService.delete(for: KeychainService.bearerTokenKey(for: profile.id))
        }
        keychainService.delete(for: KeychainService.legacyBearerTokenKey)
        profileStore.removeAll()
        settingsService.clear()
        invalidateTokenCache()
    }

    func markActiveUnauthorized() {
        guard let id = activeSourceId else { return }
        profileStore.markError(id, .unauthorized)
    }

    func markActiveOffline() {
        guard let id = activeSourceId else { return }
        profileStore.markError(id, .offline)
    }

    func markActiveReachable(displayName: String? = nil) {
        guard let id = activeSourceId else { return }
        profileStore.updateProfile(id) { profile in
            profile.lastError = nil
            profile.lastReachableAt = Date()
            if let displayName, !displayName.isEmpty, profile.displayName.isEmpty || profile.displayName == profile.hostLabel {
                profile.displayName = displayName
            }
        }
    }

    // MARK: - Private

    private func syncLegacyConfiguredFlag() {
        if profileStore.activeProfile != nil {
            settingsService.isConfigured = true
            settingsService.serverURLString = profileStore.activeProfile?.baseURL.absoluteString
        }
    }

    private func invalidateTokenCache() {
        lock.lock()
        cachedActiveToken = nil
        cachedActiveSourceId = nil
        refreshCachedTokenUnlocked()
        lock.unlock()
    }

    private func refreshCachedTokenUnlocked() {
        cachedActiveSourceId = profileStore.activeSourceId
        if let id = cachedActiveSourceId {
            cachedActiveToken = keychainService.read(for: KeychainService.bearerTokenKey(for: id))
        } else {
            cachedActiveToken = nil
        }
    }
}

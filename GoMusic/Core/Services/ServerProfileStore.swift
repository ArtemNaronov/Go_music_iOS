import Foundation

/// Persists multi-server profiles. Tokens stay in Keychain (`bearerToken.<uuid>`).
final class ServerProfileStore: @unchecked Sendable {
    private enum Keys {
        static let profiles = "com.gomusic.sources.profiles"
        static let activeSourceID = "com.gomusic.sources.activeSourceId"
        static let didMigrate = "com.gomusic.sources.didMigrateLegacy"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var profiles: [ServerProfile] {
        lock.lock()
        defer { lock.unlock() }
        return loadProfilesUnlocked()
    }

    var activeSourceId: UUID? {
        lock.lock()
        defer { lock.unlock() }
        return activeSourceIdUnlocked()
    }

    var activeProfile: ServerProfile? {
        lock.lock()
        defer { lock.unlock() }
        guard let id = activeSourceIdUnlocked() else { return nil }
        return loadProfilesUnlocked().first { $0.id == id }
    }

    func profile(id: UUID) -> ServerProfile? {
        lock.lock()
        defer { lock.unlock() }
        return loadProfilesUnlocked().first { $0.id == id }
    }

    func profile(matchingNormalizedURL url: URL) -> ServerProfile? {
        let key = url.sourceIdentityKey
        lock.lock()
        defer { lock.unlock() }
        return loadProfilesUnlocked().first { $0.baseURL.sourceIdentityKey == key }
    }

    @discardableResult
    func upsert(
        baseURL: URL,
        displayName: String,
        inviteID: String?,
        activate: Bool,
        markReachable: Bool,
        clearError: Bool
    ) -> ServerProfile {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        var items = loadProfilesUnlocked()
        let identity = baseURL.sourceIdentityKey

        if let index = items.firstIndex(where: { $0.baseURL.sourceIdentityKey == identity }) {
            items[index].baseURL = baseURL
            if !displayName.isEmpty {
                items[index].displayName = displayName
            }
            if let inviteID {
                items[index].inviteID = inviteID
            }
            items[index].lastUsedAt = now
            if markReachable {
                items[index].lastReachableAt = now
            }
            if clearError {
                items[index].lastError = nil
            }
            saveProfilesUnlocked(items)
            if activate {
                setActiveSourceIdUnlocked(items[index].id)
            }
            return items[index]
        }

        var created = ServerProfile.make(
            displayName: displayName.isEmpty ? (baseURL.host() ?? "Server") : displayName,
            baseURL: baseURL,
            inviteID: inviteID,
            now: now
        )
        if markReachable {
            created.lastReachableAt = now
        }
        items.append(created)
        saveProfilesUnlocked(items)
        if activate || activeSourceIdUnlocked() == nil {
            setActiveSourceIdUnlocked(created.id)
        }
        return created
    }

    func setActive(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard loadProfilesUnlocked().contains(where: { $0.id == id }) else { return false }
        var items = loadProfilesUnlocked()
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].lastUsedAt = Date()
            saveProfilesUnlocked(items)
        }
        setActiveSourceIdUnlocked(id)
        return true
    }

    func updateProfile(_ id: UUID, mutate: (inout ServerProfile) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var items = loadProfilesUnlocked()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        mutate(&items[index])
        saveProfilesUnlocked(items)
    }

    func markError(_ id: UUID, _ error: SourceError?) {
        updateProfile(id) { profile in
            profile.lastError = error
            if error == nil {
                profile.lastReachableAt = Date()
            }
        }
    }

    @discardableResult
    func remove(_ id: UUID) -> ServerProfile? {
        lock.lock()
        defer { lock.unlock() }
        var items = loadProfilesUnlocked()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = items.remove(at: index)
        saveProfilesUnlocked(items)

        if activeSourceIdUnlocked() == id {
            setActiveSourceIdUnlocked(items.sorted { $0.lastUsedAt > $1.lastUsedAt }.first?.id)
        }
        return removed
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Keys.profiles)
        defaults.removeObject(forKey: Keys.activeSourceID)
    }

    /// One-shot migration from single serverURL + bearerToken.
    func migrateFromLegacyIfNeeded(
        legacyURLString: String?,
        legacyToken: String?,
        keychain: KeychainService
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard !defaults.bool(forKey: Keys.didMigrate) else { return }

        if !loadProfilesUnlocked().isEmpty {
            defaults.set(true, forKey: Keys.didMigrate)
            return
        }

        defer { defaults.set(true, forKey: Keys.didMigrate) }

        guard let legacyURLString,
              let url = URL.normalizedSource(from: legacyURLString),
              let token = legacyToken, !token.isEmpty else {
            return
        }

        let profile = ServerProfile.make(
            displayName: url.host() ?? "Server",
            baseURL: url
        )
        saveProfilesUnlocked([profile])
        setActiveSourceIdUnlocked(profile.id)

        let namespacedKey = KeychainService.bearerTokenKey(for: profile.id)
        try? keychain.save(token, for: namespacedKey)
        keychain.delete(for: KeychainService.legacyBearerTokenKey)
    }

    // MARK: - Private

    private func loadProfilesUnlocked() -> [ServerProfile] {
        guard let data = defaults.data(forKey: Keys.profiles) else { return [] }
        return (try? JSONDecoder().decode([ServerProfile].self, from: data)) ?? []
    }

    private func saveProfilesUnlocked(_ profiles: [ServerProfile]) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        defaults.set(data, forKey: Keys.profiles)
    }

    private func activeSourceIdUnlocked() -> UUID? {
        guard let raw = defaults.string(forKey: Keys.activeSourceID) else { return nil }
        return UUID(uuidString: raw)
    }

    private func setActiveSourceIdUnlocked(_ id: UUID?) {
        if let id {
            defaults.set(id.uuidString, forKey: Keys.activeSourceID)
        } else {
            defaults.removeObject(forKey: Keys.activeSourceID)
        }
    }
}

extension KeychainService {
    static let legacyBearerTokenKey = "bearerToken"

    static func bearerTokenKey(for sourceId: UUID) -> String {
        "bearerToken.\(sourceId.uuidString)"
    }
}

import Foundation

/// Локальная история: недавно сыгранные треки и mood-запросы (per sourceId).
final class LocalHistoryStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()
    private let maxPlayed = 40
    private let maxMoods = 8
    private let sourceIDProvider: () -> UUID?

    init(
        defaults: UserDefaults = .standard,
        sourceIDProvider: @escaping () -> UUID? = { nil }
    ) {
        self.defaults = defaults
        self.sourceIDProvider = sourceIDProvider
    }

    func recordPlayed(_ track: Track) {
        lock.lock()
        defer { lock.unlock() }

        var items = loadPlayedUnlocked()
        items.removeAll { $0.id == track.id }
        items.insert(track, at: 0)
        if items.count > maxPlayed {
            items = Array(items.prefix(maxPlayed))
        }
        savePlayedUnlocked(items)
    }

    func recentlyPlayed(limit: Int = 12) -> [Track] {
        lock.lock()
        defer { lock.unlock() }
        return Array(loadPlayedUnlocked().prefix(max(limit, 0)))
    }

    func recordMood(_ mood: String) {
        let trimmed = mood.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var items = loadMoodsUnlocked()
        items.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        items.insert(trimmed, at: 0)
        if items.count > maxMoods {
            items = Array(items.prefix(maxMoods))
        }
        defaults.set(items, forKey: moodsKeyUnlocked())
    }

    func recentMoods(limit: Int = 5) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(loadMoodsUnlocked().prefix(max(limit, 0)))
    }

    func clear(sourceId: UUID? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let id = sourceId ?? sourceIDProvider()
        if let id {
            defaults.removeObject(forKey: Self.playedKey(for: id))
            defaults.removeObject(forKey: Self.moodsKey(for: id))
        } else {
            defaults.removeObject(forKey: LegacyKeys.recentlyPlayed)
            defaults.removeObject(forKey: LegacyKeys.recentMoods)
        }
    }

    /// Move pre-multi-source history under the migrated first profile.
    func migrateLegacyIfNeeded(to sourceId: UUID) {
        lock.lock()
        defer { lock.unlock() }

        let playedKey = Self.playedKey(for: sourceId)
        let moodsKey = Self.moodsKey(for: sourceId)

        if defaults.data(forKey: playedKey) == nil,
           let legacy = defaults.data(forKey: LegacyKeys.recentlyPlayed) {
            defaults.set(legacy, forKey: playedKey)
            defaults.removeObject(forKey: LegacyKeys.recentlyPlayed)
        }

        if defaults.stringArray(forKey: moodsKey) == nil,
           let legacy = defaults.stringArray(forKey: LegacyKeys.recentMoods) {
            defaults.set(legacy, forKey: moodsKey)
            defaults.removeObject(forKey: LegacyKeys.recentMoods)
        }
    }

    // MARK: - Private

    private enum LegacyKeys {
        static let recentlyPlayed = "com.gomusic.history.recentlyPlayed"
        static let recentMoods = "com.gomusic.history.recentMoods"
    }

    private static func playedKey(for sourceId: UUID) -> String {
        "com.gomusic.history.\(sourceId.uuidString).recentlyPlayed"
    }

    private static func moodsKey(for sourceId: UUID) -> String {
        "com.gomusic.history.\(sourceId.uuidString).recentMoods"
    }

    private func playedKeyUnlocked() -> String {
        if let id = sourceIDProvider() {
            return Self.playedKey(for: id)
        }
        return LegacyKeys.recentlyPlayed
    }

    private func moodsKeyUnlocked() -> String {
        if let id = sourceIDProvider() {
            return Self.moodsKey(for: id)
        }
        return LegacyKeys.recentMoods
    }

    private func loadPlayedUnlocked() -> [Track] {
        guard let data = defaults.data(forKey: playedKeyUnlocked()) else { return [] }
        return (try? JSONDecoder().decode([Track].self, from: data)) ?? []
    }

    private func savePlayedUnlocked(_ tracks: [Track]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: playedKeyUnlocked())
    }

    private func loadMoodsUnlocked() -> [String] {
        defaults.stringArray(forKey: moodsKeyUnlocked()) ?? []
    }
}

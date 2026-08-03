import Foundation

/// Локальная история: недавно сыгранные треки и mood-запросы.
final class LocalHistoryStore: @unchecked Sendable {
    private enum Keys {
        static let recentlyPlayed = "com.gomusic.history.recentlyPlayed"
        static let recentMoods = "com.gomusic.history.recentMoods"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()
    private let maxPlayed = 40
    private let maxMoods = 8

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
        defaults.set(items, forKey: Keys.recentMoods)
    }

    func recentMoods(limit: Int = 5) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(loadMoodsUnlocked().prefix(max(limit, 0)))
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Keys.recentlyPlayed)
        defaults.removeObject(forKey: Keys.recentMoods)
    }

    // MARK: - Private

    private func loadPlayedUnlocked() -> [Track] {
        guard let data = defaults.data(forKey: Keys.recentlyPlayed) else { return [] }
        return (try? JSONDecoder().decode([Track].self, from: data)) ?? []
    }

    private func savePlayedUnlocked(_ tracks: [Track]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: Keys.recentlyPlayed)
    }

    private func loadMoodsUnlocked() -> [String] {
        defaults.stringArray(forKey: Keys.recentMoods) ?? []
    }
}

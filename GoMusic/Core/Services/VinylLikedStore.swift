import Foundation

/// Local liked-songs playlist until a backend likes endpoint exists.
/// Persists full `Track` metadata so the list works offline. Namespaced per sourceId.
final class VinylLikedStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let lock = NSLock()
    private let sourceIDProvider: () -> UUID?
    /// Legacy ID-only likes waiting for metadata resolution (active source).
    private var orphanIDs: Set<String> = []
    private var loadedSourceId: UUID?

    init(
        defaults: UserDefaults = .standard,
        sourceIDProvider: @escaping () -> UUID? = { nil }
    ) {
        self.defaults = defaults
        self.sourceIDProvider = sourceIDProvider
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansUnlocked()
    }

    func contains(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()
        if orphanIDs.contains(id) { return true }
        return loadTracksUnlocked().contains { $0.id == id }
    }

    func likedIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()
        return Set(loadTracksUnlocked().map(\.id)).union(orphanIDs)
    }

    func allTracks() -> [Track] {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()
        return loadTracksUnlocked()
    }

    func unresolvedIDs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()
        return Array(orphanIDs)
    }

    @discardableResult
    func like(_ track: Track) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()

        orphanIDs.remove(track.id)
        var items = loadTracksUnlocked()
        items.removeAll { $0.id == track.id }
        items.insert(track, at: 0)
        saveTracksUnlocked(items)
        persistOrphanIDsUnlocked()
        return true
    }

    @discardableResult
    func unlike(id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()

        let hadOrphan = orphanIDs.remove(id) != nil
        var items = loadTracksUnlocked()
        let hadTrack = items.contains { $0.id == id }
        items.removeAll { $0.id == id }
        saveTracksUnlocked(items)
        persistOrphanIDsUnlocked()
        return hadOrphan || hadTrack
    }

    @discardableResult
    func toggle(_ track: Track) -> Bool {
        if contains(track.id) {
            unlike(id: track.id)
            return false
        }
        like(track)
        return true
    }

    func resolve(track: Track) {
        lock.lock()
        defer { lock.unlock() }
        reloadOrphansIfSourceChangedUnlocked()
        guard orphanIDs.contains(track.id) || loadTracksUnlocked().contains(where: { $0.id == track.id }) else {
            return
        }
        orphanIDs.remove(track.id)
        var items = loadTracksUnlocked()
        if let index = items.firstIndex(where: { $0.id == track.id }) {
            items[index] = track
        } else {
            items.append(track)
        }
        saveTracksUnlocked(items)
        persistOrphanIDsUnlocked()
    }

    func filterLiked(from tracks: [Track]) -> [Track] {
        let ids = likedIDs()
        return tracks.filter { ids.contains($0.id) }
    }

    func clear(sourceId: UUID) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: Self.tracksKey(for: sourceId))
        defaults.removeObject(forKey: Self.legacyIDsKey(for: sourceId))
        if loadedSourceId == sourceId {
            orphanIDs = []
            loadedSourceId = nil
        }
    }

    func migrateLegacyIfNeeded(to sourceId: UUID) {
        lock.lock()
        defer { lock.unlock() }

        let tracksKey = Self.tracksKey(for: sourceId)
        let idsKey = Self.legacyIDsKey(for: sourceId)

        if defaults.data(forKey: tracksKey) == nil,
           let legacy = defaults.data(forKey: LegacyKeys.tracks) {
            defaults.set(legacy, forKey: tracksKey)
            defaults.removeObject(forKey: LegacyKeys.tracks)
        }

        if defaults.stringArray(forKey: idsKey) == nil,
           let legacy = defaults.stringArray(forKey: LegacyKeys.legacyIDs) {
            defaults.set(legacy, forKey: idsKey)
            defaults.removeObject(forKey: LegacyKeys.legacyIDs)
        }

        reloadOrphansUnlocked()
    }

    // MARK: - Private

    private enum LegacyKeys {
        static let legacyIDs = "vinyl.liked.trackIDs"
        static let tracks = "vinyl.liked.tracks"
    }

    private static func tracksKey(for sourceId: UUID) -> String {
        "vinyl.liked.\(sourceId.uuidString).tracks"
    }

    private static func legacyIDsKey(for sourceId: UUID) -> String {
        "vinyl.liked.\(sourceId.uuidString).trackIDs"
    }

    private func tracksKeyUnlocked() -> String {
        if let id = sourceIDProvider() {
            return Self.tracksKey(for: id)
        }
        return LegacyKeys.tracks
    }

    private func legacyIDsKeyUnlocked() -> String {
        if let id = sourceIDProvider() {
            return Self.legacyIDsKey(for: id)
        }
        return LegacyKeys.legacyIDs
    }

    private func reloadOrphansIfSourceChangedUnlocked() {
        let current = sourceIDProvider()
        if current != loadedSourceId {
            reloadOrphansUnlocked()
        }
    }

    private func reloadOrphansUnlocked() {
        loadedSourceId = sourceIDProvider()
        orphanIDs = loadOrphanIDsUnlocked()
    }

    private func loadTracksUnlocked() -> [Track] {
        guard let data = defaults.data(forKey: tracksKeyUnlocked()) else { return [] }
        return (try? JSONDecoder().decode([Track].self, from: data)) ?? []
    }

    private func saveTracksUnlocked(_ tracks: [Track]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: tracksKeyUnlocked())
        defaults.set(tracks.map(\.id) + Array(orphanIDs), forKey: legacyIDsKeyUnlocked())
    }

    private func loadOrphanIDsUnlocked() -> Set<String> {
        let legacy = Set(defaults.stringArray(forKey: legacyIDsKeyUnlocked()) ?? [])
        let known = Set(loadTracksUnlocked().map(\.id))
        return legacy.subtracting(known)
    }

    private func persistOrphanIDsUnlocked() {
        let ids = loadTracksUnlocked().map(\.id) + Array(orphanIDs)
        defaults.set(ids, forKey: legacyIDsKeyUnlocked())
    }
}

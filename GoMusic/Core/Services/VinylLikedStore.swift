import Foundation

/// Local liked-songs playlist until a backend likes endpoint exists.
/// Persists full `Track` metadata so the list works offline.
final class VinylLikedStore: @unchecked Sendable {
    private enum Keys {
        static let legacyIDs = "vinyl.liked.trackIDs"
        static let tracks = "vinyl.liked.tracks"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()
    /// Legacy ID-only likes waiting for metadata resolution.
    private var orphanIDs: Set<String> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lock.lock()
        defer { lock.unlock() }
        orphanIDs = loadOrphanIDsUnlocked()
    }

    func contains(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if orphanIDs.contains(id) { return true }
        return loadTracksUnlocked().contains { $0.id == id }
    }

    func likedIDs() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(loadTracksUnlocked().map(\.id)).union(orphanIDs)
    }

    func allTracks() -> [Track] {
        lock.lock()
        defer { lock.unlock() }
        return loadTracksUnlocked()
    }

    func unresolvedIDs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(orphanIDs)
    }

    /// Inserts or moves track to the front. Returns whether it is liked after the call.
    @discardableResult
    func like(_ track: Track) -> Bool {
        lock.lock()
        defer { lock.unlock() }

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

        let hadOrphan = orphanIDs.remove(id) != nil
        var items = loadTracksUnlocked()
        let hadTrack = items.contains { $0.id == id }
        items.removeAll { $0.id == id }
        saveTracksUnlocked(items)
        persistOrphanIDsUnlocked()
        return hadOrphan || hadTrack
    }

    /// Toggles membership. Returns `true` when the track is liked afterwards.
    @discardableResult
    func toggle(_ track: Track) -> Bool {
        if contains(track.id) {
            unlike(id: track.id)
            return false
        }
        like(track)
        return true
    }

    /// Promotes a legacy orphan ID into a full track entry.
    func resolve(track: Track) {
        lock.lock()
        defer { lock.unlock() }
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

    // MARK: - Private

    private func loadTracksUnlocked() -> [Track] {
        guard let data = defaults.data(forKey: Keys.tracks) else { return [] }
        return (try? JSONDecoder().decode([Track].self, from: data)) ?? []
    }

    private func saveTracksUnlocked(_ tracks: [Track]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        defaults.set(data, forKey: Keys.tracks)
        // Keep legacy key in sync for any leftover readers.
        defaults.set(tracks.map(\.id) + Array(orphanIDs), forKey: Keys.legacyIDs)
    }

    private func loadOrphanIDsUnlocked() -> Set<String> {
        let legacy = Set(defaults.stringArray(forKey: Keys.legacyIDs) ?? [])
        let known = Set(loadTracksUnlocked().map(\.id))
        return legacy.subtracting(known)
    }

    private func persistOrphanIDsUnlocked() {
        let ids = loadTracksUnlocked().map(\.id) + Array(orphanIDs)
        defaults.set(ids, forKey: Keys.legacyIDs)
    }
}

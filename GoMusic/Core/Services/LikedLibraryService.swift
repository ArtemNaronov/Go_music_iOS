import Foundation
import Observation

/// Liked songs playlist + durable offline downloads.
/// Unlike removes the track from the playlist and deletes its local audio file.
@Observable
@MainActor
final class LikedLibraryService {
    private(set) var tracks: [Track] = []
    private(set) var downloadedIDs: Set<String> = []
    private(set) var downloadingIDs: Set<String> = []
    private(set) var isDownloadingAll = false

    @ObservationIgnored private let store: VinylLikedStore
    @ObservationIgnored private let streamCache: StreamCacheService
    @ObservationIgnored private let apiClient: APIClient
    @ObservationIgnored private let musicRepository: MusicRepository
    @ObservationIgnored private var downloadTasks: [String: Task<Void, Never>] = [:]

    init(
        store: VinylLikedStore,
        streamCache: StreamCacheService,
        apiClient: APIClient,
        musicRepository: MusicRepository
    ) {
        self.store = store
        self.streamCache = streamCache
        self.apiClient = apiClient
        self.musicRepository = musicRepository
        tracks = store.allTracks()
    }

    func contains(_ id: String) -> Bool {
        store.contains(id)
    }

    func refresh() async {
        await refresh(resolveRemoteOrphans: true)
    }

    /// Local store + disk cache only — safe while offline (no API).
    func refreshLocal() async {
        await refresh(resolveRemoteOrphans: false)
    }

    private func refresh(resolveRemoteOrphans: Bool) async {
        if resolveRemoteOrphans {
            await resolveOrphansIfNeeded()
        }
        tracks = store.allTracks()
        await refreshDownloadedIDs()
        await streamCache.pin(trackIDs: Set(tracks.map(\.id)).intersection(downloadedIDs))
    }

    @discardableResult
    func toggleLike(_ track: Track) async -> Bool {
        let liked = store.toggle(track)
        tracks = store.allTracks()
        NotificationCenter.default.post(name: AppNotification.likedTracksDidChange, object: nil)

        if liked {
            // Like alone does not download — use explicit download from Liked Songs.
        } else {
            downloadTasks[track.id]?.cancel()
            downloadTasks[track.id] = nil
            downloadingIDs.remove(track.id)
            await streamCache.unpin(trackID: track.id)
            await streamCache.removeCached(for: track)
            downloadedIDs.remove(track.id)
        }

        return liked
    }

    func unlike(_ track: Track) async {
        guard store.contains(track.id) else { return }
        _ = await toggleLike(track)
    }

    func isDownloaded(_ track: Track) -> Bool {
        downloadedIDs.contains(track.id)
    }

    func download(_ track: Track) async {
        guard store.contains(track.id) else { return }
        if downloadedIDs.contains(track.id) {
            await streamCache.pin(trackID: track.id)
            return
        }
        guard downloadTasks[track.id] == nil else { return }

        downloadingIDs.insert(track.id)
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.downloadingIDs.remove(track.id)
                self.downloadTasks[track.id] = nil
            }
            do {
                if await self.streamCache.cachedURL(for: track) != nil {
                    await self.streamCache.pin(trackID: track.id)
                    self.downloadedIDs.insert(track.id)
                    return
                }
                let request = try self.apiClient.makeStreamRequest(for: track.id)
                _ = try await self.streamCache.playbackURL(for: track, request: request)
                await self.streamCache.pin(trackID: track.id)
                self.downloadedIDs.insert(track.id)
            } catch is CancellationError {
                return
            } catch {
                PlayerDebugLog.warn(
                    "liked download failed: \(error.localizedDescription)",
                    category: "Cache"
                )
            }
        }
        downloadTasks[track.id] = task
        await task.value
    }

    func downloadAllMissing() async {
        guard !isDownloadingAll else { return }
        isDownloadingAll = true
        defer { isDownloadingAll = false }

        let missing = tracks.filter { !downloadedIDs.contains($0.id) }
        for track in missing {
            guard !Task.isCancelled else { break }
            await download(track)
        }
    }

    func availableOffline(from list: [Track]? = nil) -> [Track] {
        let source = list ?? tracks
        return source.filter { downloadedIDs.contains($0.id) }
    }

    // MARK: - Private

    private func refreshDownloadedIDs() async {
        var ids = Set<String>()
        for track in tracks {
            if await streamCache.isCached(trackID: track.id, format: track.format) {
                ids.insert(track.id)
            }
        }
        downloadedIDs = ids
    }

    private func resolveOrphansIfNeeded() async {
        let orphans = store.unresolvedIDs()
        guard !orphans.isEmpty else { return }

        for id in orphans {
            do {
                let track = try await musicRepository.fetchTrack(id: id)
                store.resolve(track: track)
            } catch {
                // Keep orphan; may resolve later when online.
                continue
            }
        }
    }
}

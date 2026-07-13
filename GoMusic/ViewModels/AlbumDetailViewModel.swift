import Foundation
import Observation

@Observable
@MainActor
final class AlbumDetailViewModel {
    var album: Album

    var tracks: [Track] = []
    var isLoading = false
    var errorMessage: String?

    private let musicRepository: MusicRepository
    private var metadataPollTask: Task<Void, Never>?

    init(album: Album, musicRepository: MusicRepository) {
        self.album = album
        self.musicRepository = musicRepository
    }

    func load() async {
        isLoading = tracks.isEmpty
        errorMessage = nil
        defer { isLoading = false }

        await refreshAlbumMetadata()
        await loadTracksIfNeeded()
        startMetadataPollingIfNeeded()
    }

    func stopPolling() {
        metadataPollTask?.cancel()
        metadataPollTask = nil
    }

    // MARK: - Private

    private func loadTracksIfNeeded() async {
        do {
            tracks = try await musicRepository.fetchTracksForAlbum(album)
        } catch {
            if tracks.isEmpty {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    @discardableResult
    private func refreshAlbumMetadata() async -> Bool {
        do {
            album = try await musicRepository.fetchAlbum(id: album.id)
            return true
        } catch {
            // Старый сервер без GET /albums/{id} — остаёмся на album из списка.
            return false
        }
    }

    private func startMetadataPollingIfNeeded() {
        guard album.isMetadataPending else {
            stopPolling()
            return
        }

        metadataPollTask?.cancel()
        metadataPollTask = Task { [weak self] in
            for _ in 0..<24 {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                guard self.album.isMetadataPending else { return }
                _ = await self.refreshAlbumMetadata()
                if !self.album.isMetadataPending { return }
            }
        }
    }
}

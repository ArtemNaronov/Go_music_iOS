import Foundation
import Observation

@Observable
@MainActor
final class ArtistAlbumsViewModel {
    let artist: Artist

    var albums: [Album] = []
    var isLoading = false
    var isLoadingMore = false
    var errorMessage: String?
    var hasMore = true

    var isStartingArtistRadio = false

    private let musicRepository: MusicRepository
    private var currentPage = 0
    private var loadGeneration = 0

    init(artist: Artist, musicRepository: MusicRepository) {
        self.artist = artist
        self.musicRepository = musicRepository
    }

    func load() async {
        guard albums.isEmpty else { return }
        await reload()
    }

    func reload() async {
        loadGeneration += 1
        let generation = loadGeneration

        currentPage = 0
        hasMore = true
        isLoading = true
        errorMessage = nil
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }

        do {
            let response = try await musicRepository.fetchAlbums(page: 1, artistID: artist.id)
            guard generation == loadGeneration else { return }
            albums = response.items
            currentPage = 1
            hasMore = response.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            albums = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadMoreIfNeeded(currentItem: Album) async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        guard albums.last?.id == currentItem.id else { return }

        let generation = loadGeneration
        isLoadingMore = true
        defer {
            if generation == loadGeneration {
                isLoadingMore = false
            }
        }

        do {
            let response = try await musicRepository.fetchAlbums(
                page: currentPage + 1,
                artistID: artist.id
            )
            guard generation == loadGeneration else { return }
            albums.append(contentsOf: response.items)
            currentPage += 1
            hasMore = response.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func startArtistRadio(playerService: PlayerService, forceRestart: Bool = false) async {
        guard !isStartingArtistRadio else { return }

        isStartingArtistRadio = true
        errorMessage = nil
        defer { isStartingArtistRadio = false }

        await playerService.startArtistRadio(
            artistID: artist.id,
            title: "\(artist.name) Radio",
            forceRestart: forceRestart
        )

        if let error = playerService.state.playbackError {
            errorMessage = error
        }
    }

    func isArtistRadioActive(playerState: PlayerState) -> Bool {
        playerState.isRadioMode
            && playerState.radioKind == .artist
            && playerState.radioContextID == artist.id
    }
}

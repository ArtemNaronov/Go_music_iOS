import Foundation
import Observation

@Observable
@MainActor
final class ArtistsViewModel {
    var artists: [Artist] = []
    var searchText = ""
    var isLoading = false
    var isLoadingMore = false
    var errorMessage: String?
    var hasMore = true

    private let musicRepository: MusicRepository
    private var currentPage = 0
    private var searchTask: Task<Void, Never>?
    private var loadGeneration = 0

    init(musicRepository: MusicRepository) {
        self.musicRepository = musicRepository
    }

    func onAppear() async {
        if artists.isEmpty {
            await reload()
        }
    }

    func onSearchTextChanged() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await reload()
        }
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
            let response = try await musicRepository.fetchArtists(
                page: 1,
                search: normalizedSearch
            )
            guard generation == loadGeneration else { return }
            artists = response.items
            currentPage = 1
            hasMore = response.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            artists = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadMoreIfNeeded(currentItem: Artist) async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        guard artists.last?.id == currentItem.id else { return }

        let generation = loadGeneration
        isLoadingMore = true
        defer {
            if generation == loadGeneration {
                isLoadingMore = false
            }
        }

        do {
            let response = try await musicRepository.fetchArtists(
                page: currentPage + 1,
                search: normalizedSearch
            )
            guard generation == loadGeneration else { return }
            artists.append(contentsOf: response.items)
            currentPage += 1
            hasMore = response.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private var normalizedSearch: String? {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

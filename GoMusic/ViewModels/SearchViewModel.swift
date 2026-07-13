import Foundation
import Observation

@Observable
@MainActor
final class SearchViewModel {
    var searchText = ""
    var artists: [Artist] = []
    var albums: [Album] = []
    var tracks: [Track] = []
    var isSearching = false
    var errorMessage: String?
    var hasSearched = false

    private let musicRepository: MusicRepository
    private var searchTask: Task<Void, Never>?
    private var searchGeneration = 0

    init(musicRepository: MusicRepository) {
        self.musicRepository = musicRepository
    }

    var isEmptyResult: Bool {
        hasSearched && artists.isEmpty && albums.isEmpty && tracks.isEmpty
    }

    func onSearchTextChanged() {
        searchTask?.cancel()

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchGeneration += 1
            clearResults()
            return
        }

        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await performSearch(query: query)
        }
    }

    func performSearch(query: String? = nil) async {
        let trimmed = (query ?? searchText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchGeneration += 1
            clearResults()
            return
        }

        searchGeneration += 1
        let generation = searchGeneration

        isSearching = true
        errorMessage = nil
        defer {
            if generation == searchGeneration {
                isSearching = false
            }
        }

        do {
            let response = try await musicRepository.search(query: trimmed)
            guard generation == searchGeneration else { return }
            artists = response.artists
            albums = response.albums
            tracks = response.tracks
            hasSearched = true
        } catch is CancellationError {
            return
        } catch {
            guard generation == searchGeneration else { return }
            artists = []
            albums = []
            tracks = []
            hasSearched = true
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func clearResults() {
        artists = []
        albums = []
        tracks = []
        hasSearched = false
        errorMessage = nil
        isSearching = false
    }
}

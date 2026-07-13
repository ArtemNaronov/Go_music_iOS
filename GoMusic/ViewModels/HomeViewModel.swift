import Foundation
import Observation

@Observable
@MainActor
final class HomeViewModel {
    var libraryTrackCount: Int?
    var isLoading = false
    var isStartingRadio = false
    var errorMessage: String?

    private let musicRepository: MusicRepository
    private let playerService: PlayerService

    init(musicRepository: MusicRepository, playerService: PlayerService) {
        self.musicRepository = musicRepository
        self.playerService = playerService
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            libraryTrackCount = try await musicRepository.fetchLibraryTrackCount()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func startRadio() async {
        guard !isStartingRadio else { return }

        isStartingRadio = true
        errorMessage = nil
        defer { isStartingRadio = false }

        await playerService.startRadio()

        if let error = playerService.state.playbackError {
            errorMessage = error
        }
    }
}

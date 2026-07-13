import Foundation
import Observation

@Observable
@MainActor
final class StationsViewModel {
    var stations: [Station] = []
    var isLoading = false
    var errorMessage: String?
    var startingStationID: String?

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
            stations = try await musicRepository.fetchStations()
        } catch {
            stations = []
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func playStation(_ station: Station) async {
        guard startingStationID == nil else { return }

        startingStationID = station.id
        errorMessage = nil
        defer { startingStationID = nil }

        await playerService.startStationRadio(stationID: station.id, title: station.title)

        if let error = playerService.state.playbackError {
            errorMessage = error
        }
    }

    func isActiveStation(_ station: Station, playerState: PlayerState) -> Bool {
        playerState.isRadioMode
            && playerState.radioKind == .station
            && playerState.radioContextID == station.id
    }
}

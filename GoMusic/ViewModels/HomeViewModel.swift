import Foundation
import Observation

@Observable
@MainActor
final class HomeViewModel {
    var libraryTrackCount: Int?
    var recentlyAdded: [Track] = []
    var recentlyPlayed: [Track] = []
    var featuredArtists: [Artist] = []
    var recentMoods: [String] = []
    var isLoading = false
    var isStartingRadio = false
    var isStartingMoodRadio = false
    var errorMessage: String?
    var moodText = ""
    var isLLMAvailable = false

    static let moodSuggestions = [
        "calm evening",
        "energy",
        "focus",
        "sad day",
        "party"
    ]

    private let musicRepository: MusicRepository
    private let historyStore: LocalHistoryStore
    private let playerService: PlayerService

    init(
        musicRepository: MusicRepository,
        historyStore: LocalHistoryStore,
        playerService: PlayerService
    ) {
        self.musicRepository = musicRepository
        self.historyStore = historyStore
        self.playerService = playerService
    }

    var hasLoadedContent: Bool {
        libraryTrackCount != nil
            || !recentlyPlayed.isEmpty
            || !recentlyAdded.isEmpty
            || !featuredArtists.isEmpty
    }

    var canStartMoodRadio: Bool {
        !moodText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isStartingMoodRadio
            && (libraryTrackCount ?? 0) > 0
    }

    var moodChipSource: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for mood in recentMoods + Self.moodSuggestions {
            let key = mood.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(mood)
            if result.count >= 8 { break }
        }
        return result
    }

    func load(forceRefreshLLM: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        recentMoods = historyStore.recentMoods(limit: 5)
        recentlyPlayed = (try? await musicRepository.fetchRecentlyPlayedTracks(limit: 40)) ?? []

        async let countTask = musicRepository.fetchLibraryTrackCount()
        async let addedTask = musicRepository.fetchRecentlyAddedTracks(limit: 40)
        async let artistsTask = musicRepository.fetchArtists(page: 1)
        async let llmTask = musicRepository.isLLMAvailable(forceRefresh: forceRefreshLLM)

        do {
            libraryTrackCount = try await countTask
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }

        recentlyAdded = (try? await addedTask) ?? []
        featuredArtists = Array(((try? await artistsTask)?.items ?? []).prefix(14))
        isLLMAvailable = await llmTask
    }

    func refreshLocalHistory() {
        recentMoods = historyStore.recentMoods(limit: 5)
        recentlyPlayed = historyStore.recentlyPlayed(limit: 40)
    }

    /// Tap: play/pause current Go Radio, or start it. Long-press uses `restartRadio`.
    func startRadio() async {
        guard !isStartingRadio else { return }

        isStartingRadio = true
        errorMessage = nil
        defer { isStartingRadio = false }

        await playerService.startRadio()

        if let error = playerService.state.playbackError {
            errorMessage = error
        }
        refreshLocalHistory()
    }

    func restartRadio() async {
        guard !isStartingRadio else { return }

        isStartingRadio = true
        errorMessage = nil
        defer { isStartingRadio = false }

        await playerService.startRadio(forceRestart: true)

        if let error = playerService.state.playbackError {
            errorMessage = error
        }
        refreshLocalHistory()
    }

    func startMoodRadio(forceRestart: Bool = false) async {
        var mood = moodText.trimmingCharacters(in: .whitespacesAndNewlines)
        if mood.isEmpty,
           playerService.state.isRadioMode,
           playerService.state.radioKind == .mood,
           let title = playerService.state.radioTitle {
            mood = title
            moodText = title
        }
        guard !mood.isEmpty, !isStartingMoodRadio, (libraryTrackCount ?? 0) > 0 else { return }

        isStartingMoodRadio = true
        errorMessage = nil
        defer { isStartingMoodRadio = false }

        await playerService.startMoodRadio(mood: mood, forceRestart: forceRestart)

        if let error = playerService.state.playbackError {
            errorMessage = error
        } else {
            historyStore.recordMood(mood)
            recentMoods = historyStore.recentMoods(limit: 5)
        }
        refreshLocalHistory()
    }

    func applyMoodSuggestion(_ suggestion: String) {
        moodText = suggestion
    }

    func playMoodSuggestion(_ suggestion: String) async {
        moodText = suggestion
        await startMoodRadio()
    }
}

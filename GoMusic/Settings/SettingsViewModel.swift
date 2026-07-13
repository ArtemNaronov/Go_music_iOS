import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    var serverURLText = ""
    var bearerToken = ""
    var isTestingConnection = false
    var isRescanning = false
    var statusMessage: String?
    var isError = false

    private let settingsRepository: SettingsRepository
    private let musicRepository: MusicRepository
    private let imageLoader: ImageLoader
    private let streamCacheService: StreamCacheService

    init(
        settingsRepository: SettingsRepository,
        musicRepository: MusicRepository,
        imageLoader: ImageLoader,
        streamCacheService: StreamCacheService
    ) {
        self.settingsRepository = settingsRepository
        self.musicRepository = musicRepository
        self.imageLoader = imageLoader
        self.streamCacheService = streamCacheService

        if let url = settingsRepository.serverURL {
            serverURLText = url.absoluteString
        }
        if let token = settingsRepository.bearerToken {
            bearerToken = token
        }
    }

    var cacheSizeText = "—"

    var appVersion: String {
        Bundle.appVersion
    }

    func saveSettings() async {
        guard let serverURL = URL.normalized(from: serverURLText) else {
            showError(APIError.invalidURL.errorDescription ?? "Invalid URL")
            return
        }

        let token = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            showError("Bearer Token is required.")
            return
        }

        do {
            try settingsRepository.save(
                settings: ConnectionSettings(serverURL: serverURL, bearerToken: token)
            )
            showSuccess("Settings saved.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    func testConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }

        await saveSettingsSilently()

        do {
            try await musicRepository.testConnection()
            showSuccess("Connection successful.")
        } catch {
            showError((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func rescanLibrary() async {
        isRescanning = true
        defer { isRescanning = false }

        do {
            let response = try await musicRepository.rescanLibrary()
            if let count = response.tracksFound {
                showSuccess("Library rescan complete. \(count) tracks found.")
            } else {
                showSuccess("Library rescan started.")
            }
        } catch {
            showError((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func refreshCacheSize() async {
        let imageBytes = await imageLoader.cacheSizeInBytes()
        let audioBytes = await streamCacheService.cacheSizeInBytes()
        cacheSizeText = ByteCountFormatterHelper.string(from: imageBytes + audioBytes)
    }

    func clearImageCache() async {
        await imageLoader.clearCache()
        await refreshCacheSize()
        showSuccess("Image cache cleared.")
    }

    func clearAudioCache() async {
        await streamCacheService.clearCache()
        await refreshCacheSize()
        showSuccess("Audio cache cleared.")
    }

    func clearAllCache() async {
        await imageLoader.clearCache()
        await streamCacheService.clearCache()
        await refreshCacheSize()
        showSuccess("All caches cleared.")
    }

    private func saveSettingsSilently() async {
        guard let serverURL = URL.normalized(from: serverURLText),
              !bearerToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        try? settingsRepository.save(
            settings: ConnectionSettings(
                serverURL: serverURL,
                bearerToken: bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        )
    }

    private var statusDismissTask: Task<Void, Never>?

    private func showSuccess(_ message: String) {
        presentStatus(message, isError: false)
    }

    private func showError(_ message: String) {
        presentStatus(message, isError: true)
    }

    private func presentStatus(_ message: String, isError: Bool) {
        statusDismissTask?.cancel()
        statusMessage = message
        self.isError = isError

        statusDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            statusMessage = nil
        }
    }
}

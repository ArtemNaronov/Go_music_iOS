import Foundation
import Observation

@Observable
@MainActor
final class SettingsViewModel {
    var serverURLText = ""
    var bearerToken = ""
    var isTestingConnection = false
    var isRescanning = false
    var isSwitchingSource = false
    var statusMessage: String?
    var isError = false
    var profiles: [ServerProfile] = []
    var activeSourceId: UUID?
    var displayNameForActive = ""

    private let dependencies: AppDependencies
    private let settingsRepository: SettingsRepository
    private let musicRepository: MusicRepository
    private let imageLoader: ImageLoader
    private let streamCacheService: StreamCacheService

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.settingsRepository = dependencies.settingsRepository
        self.musicRepository = dependencies.musicRepository
        self.imageLoader = dependencies.imageLoader
        self.streamCacheService = dependencies.streamCacheService
        reloadFromStore()
    }

    var cacheSizeText = "—"

    var appVersion: String {
        Bundle.appVersion
    }

    var canRescan: Bool {
        settingsRepository.canRescanActiveSource
    }

    func reloadFromStore() {
        profiles = settingsRepository.profiles
        activeSourceId = settingsRepository.activeSourceId
        if let profile = settingsRepository.activeProfile {
            serverURLText = profile.baseURL.absoluteString
            displayNameForActive = profile.displayName
        }
        if let token = settingsRepository.bearerToken {
            bearerToken = token
        }
    }
    func saveSettings() async {
        guard let serverURL = URL.normalizedSource(from: serverURLText) else {
            showError(APIError.invalidURL.errorDescription ?? "Invalid URL")
            return
        }

        let token = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            showError("Bearer Token is required.")
            return
        }

        do {
            _ = try await dependencies.connect(
                settings: ConnectionSettings(
                    serverURL: serverURL,
                    bearerToken: token,
                    displayName: displayNameForActive.isEmpty ? nil : displayNameForActive,
                    inviteID: settingsRepository.activeProfile?.inviteID
                )
            )
            reloadFromStore()
            showSuccess("Settings saved.")
        } catch {
            showError(error.localizedDescription)
        }
    }

    func testConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }

        do {
            await dependencies.pingActiveSource()
            if settingsRepository.activeProfile?.lastError == .unauthorized {
                showError("Invalid or revoked token. Scan a new QR code.")
            } else if settingsRepository.activeProfile?.lastError == .offline {
                showError("Server is unreachable.")
            } else {
                showSuccess("Connection successful.")
            }
            reloadFromStore()
        }
    }

    func rescanLibrary() async {
        guard canRescan else {
            showError("Rescan is only available for host connections.")
            return
        }

        isRescanning = true
        defer { isRescanning = false }

        do {
            let response = try await musicRepository.rescanLibrary()
            if let count = response.tracksFound {
                showSuccess("Library rescan complete. \(count) tracks found.")
            } else {
                showSuccess("Library rescan started.")
            }
        } catch APIError.forbidden {
            showError("Rescan requires a host token.")
        } catch {
            showError((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func setActive(_ profile: ServerProfile) async {
        guard profile.id != activeSourceId else { return }
        isSwitchingSource = true
        defer { isSwitchingSource = false }

        let ok = await dependencies.setActiveSource(profile.id)
        reloadFromStore()
        if ok {
            showSuccess("Switched to \(profile.displayName).")
        } else {
            showError("Could not switch source.")
        }
    }

    func remove(_ profile: ServerProfile) async -> Bool {
        await dependencies.removeSource(profile.id)
        reloadFromStore()
        if !settingsRepository.isConfigured {
            return true
        }
        showSuccess("Removed \(profile.displayName).")
        return false
    }

    func refreshCacheSize() async {
        let imageBytes = await imageLoader.cacheSizeInBytes()
        let audioBytes = await streamCacheService.cacheSizeInBytes()
        cacheSizeText = ByteCountFormatterHelper.string(from: imageBytes + audioBytes)
    }

    func clearAllCache() async {
        await imageLoader.clearCache()
        await streamCacheService.clearCache()
        await refreshCacheSize()
        showSuccess("All caches cleared.")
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

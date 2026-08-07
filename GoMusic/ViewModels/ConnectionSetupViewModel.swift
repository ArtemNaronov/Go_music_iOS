import Foundation
import Observation

@Observable
@MainActor
final class ConnectionSetupViewModel {
    enum Mode {
        case initial
        case add
    }

    var serverURLText = ""
    var bearerToken = ""
    var displayNameText = ""
    var isConnecting = false
    var errorMessage: String?
    var isConnected = false

    private let dependencies: AppDependencies
    private var pendingInviteID: String?

    init(dependencies: AppDependencies, mode: Mode = .initial) {
        self.dependencies = dependencies

        guard mode == .initial else { return }

        if let profile = dependencies.settingsRepository.activeProfile {
            serverURLText = profile.baseURL.absoluteString
            displayNameText = profile.displayName
        }
        if let token = dependencies.settingsRepository.bearerToken {
            bearerToken = token
        }
    }

    var canConnect: Bool {
        !serverURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bearerToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isConnecting
    }

    func applyScannedPayload(_ payload: String) throws {
        let settings = try ConnectionQRCodeParser.parse(payload)
        serverURLText = settings.serverURL.absoluteString
        bearerToken = settings.bearerToken
        if let name = settings.displayName, !name.isEmpty {
            displayNameText = name
        }
        pendingInviteID = settings.inviteID
        errorMessage = nil
    }

    func connectFromQRCode(_ payload: String) async -> Bool {
        do {
            try applyScannedPayload(payload)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
        return await connect()
    }

    func connect() async -> Bool {
        errorMessage = nil
        isConnecting = true
        defer { isConnecting = false }

        guard let serverURL = URL.normalizedSource(from: serverURLText) else {
            errorMessage = APIError.invalidURL.errorDescription
            return false
        }

        let token = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = displayNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = ConnectionSettings(
            serverURL: serverURL,
            bearerToken: token,
            displayName: name.isEmpty ? nil : name,
            inviteID: pendingInviteID
        )

        do {
            _ = try await dependencies.connect(settings: settings)
            isConnected = true
            return true
        } catch {
            // Do not wipe other sources on failure.
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }
}

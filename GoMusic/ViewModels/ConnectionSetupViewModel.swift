import Foundation
import Observation

@Observable
@MainActor
final class ConnectionSetupViewModel {
    var serverURLText = ""
    var bearerToken = ""
    var isConnecting = false
    var errorMessage: String?
    var isConnected = false

    private let settingsRepository: SettingsRepository
    private let apiClient: APIClient

    init(settingsRepository: SettingsRepository, apiClient: APIClient) {
        self.settingsRepository = settingsRepository
        self.apiClient = apiClient

        if let url = settingsRepository.serverURL {
            serverURLText = url.absoluteString
        }
        if let token = settingsRepository.bearerToken {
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

        guard let serverURL = URL.normalized(from: serverURLText) else {
            errorMessage = APIError.invalidURL.errorDescription
            return false
        }

        let token = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = ConnectionSettings(serverURL: serverURL, bearerToken: token)

        do {
            try settingsRepository.save(settings: settings)
            try await apiClient.testConnection()
            isConnected = true
            return true
        } catch {
            settingsRepository.clear()
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }
}

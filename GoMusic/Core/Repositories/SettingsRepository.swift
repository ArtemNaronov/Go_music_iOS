import Foundation

final class SettingsRepository: @unchecked Sendable {
    private enum KeychainKeys {
        static let bearerToken = "bearerToken"
    }

    private var settingsService: SettingsService
    private let keychainService: KeychainService
    private let lock = NSLock()
    private var cachedToken: String?

    var serverURL: URL? {
        settingsService.serverURLString.flatMap { URL(string: $0) }
    }

    var bearerToken: String? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedToken {
            return cachedToken
        }
        let token = keychainService.read(for: KeychainKeys.bearerToken)
        cachedToken = token
        return token
    }

    var isConfigured: Bool {
        settingsService.isConfigured && serverURL != nil && bearerToken != nil
    }

    init(settingsService: SettingsService, keychainService: KeychainService) {
        self.settingsService = settingsService
        self.keychainService = keychainService
        self.cachedToken = keychainService.read(for: KeychainKeys.bearerToken)
    }

    func save(settings: ConnectionSettings) throws {
        settingsService.serverURLString = settings.serverURL.absoluteString
        try keychainService.save(settings.bearerToken, for: KeychainKeys.bearerToken)
        lock.lock()
        cachedToken = settings.bearerToken
        lock.unlock()
        settingsService.isConfigured = true
    }

    func clear() {
        settingsService.clear()
        keychainService.delete(for: KeychainKeys.bearerToken)
        lock.lock()
        cachedToken = nil
        lock.unlock()
    }
}

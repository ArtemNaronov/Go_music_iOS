import Foundation
import Observation

enum AppRoute: Equatable {
    case connectionSetup
    case main
}

@Observable
@MainActor
final class RootViewModel {
    private(set) var route: AppRoute

    private let settingsRepository: SettingsRepository

    init(settingsRepository: SettingsRepository) {
        self.settingsRepository = settingsRepository
        self.route = settingsRepository.isConfigured ? .main : .connectionSetup
    }

    func onConnectionEstablished() {
        route = .main
    }

    func onLogout() {
        settingsRepository.clear()
        route = .connectionSetup
    }

    /// Сбрасывает сессию только из основного приложения (не на экране Connect).
    func handleUnauthorized() {
        guard route == .main else { return }
        onLogout()
    }
}

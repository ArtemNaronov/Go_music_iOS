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
    /// Banner when active source needs a new QR.
    var sourceAuthMessage: String?

    private let settingsRepository: SettingsRepository
    private let dependencies: AppDependencies

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.settingsRepository = dependencies.settingsRepository
        self.route = settingsRepository.isConfigured ? .main : .connectionSetup
    }

    func onConnectionEstablished() {
        sourceAuthMessage = nil
        route = .main
    }

    func onLogout() {
        Task {
            await dependencies.removeAllSources()
            sourceAuthMessage = nil
            route = .connectionSetup
        }
    }

    /// Per-source 401 — never wipe other connections.
    func handleSourceUnauthorized(sourceIdRaw: String?) {
        guard route == .main else { return }
        let sourceId = sourceIdRaw.flatMap(UUID.init(uuidString:))
        dependencies.handleSourceUnauthorized(sourceId: sourceId)

        let name = dependencies.settingsRepository.activeProfile?.displayName ?? "Server"
        if sourceId == nil || sourceId == settingsRepository.activeSourceId {
            sourceAuthMessage = "“\(name)” needs a new QR code."
        }

        if !settingsRepository.isConfigured {
            route = .connectionSetup
        }
    }
}

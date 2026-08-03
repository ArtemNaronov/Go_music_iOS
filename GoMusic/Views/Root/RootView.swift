import SwiftUI

struct RootView: View {
    @Bindable var viewModel: RootViewModel
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        Group {
            switch viewModel.route {
            case .connectionSetup:
                ConnectionSetupContainerView(
                    settingsRepository: dependencies.settingsRepository,
                    apiClient: dependencies.apiClient,
                    onConnected: viewModel.onConnectionEstablished
                )
            case .main:
                MainTabView(onLogout: viewModel.onLogout)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.route)
        .onReceive(NotificationCenter.default.publisher(for: AppNotification.unauthorized)) { _ in
            viewModel.handleUnauthorized()
        }
    }
}

/// Держит ViewModel в @State, чтобы он не пересоздавался при каждом render RootView.
private struct ConnectionSetupContainerView: View {
    let settingsRepository: SettingsRepository
    let apiClient: APIClient
    let onConnected: () -> Void

    @State private var viewModel: ConnectionSetupViewModel

    init(
        settingsRepository: SettingsRepository,
        apiClient: APIClient,
        onConnected: @escaping () -> Void
    ) {
        self.settingsRepository = settingsRepository
        self.apiClient = apiClient
        self.onConnected = onConnected
        _viewModel = State(initialValue: ConnectionSetupViewModel(
            settingsRepository: settingsRepository,
            apiClient: apiClient
        ))
    }

    var body: some View {
        ConnectionSetupView(viewModel: viewModel, onConnected: onConnected)
    }
}

#Preview {
    let dependencies = AppDependencies()
    RootView(viewModel: RootViewModel(settingsRepository: dependencies.settingsRepository))
        .environment(dependencies)
}

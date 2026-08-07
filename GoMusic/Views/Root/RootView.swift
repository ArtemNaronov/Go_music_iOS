import SwiftUI

struct RootView: View {
    @Bindable var viewModel: RootViewModel
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        Group {
            switch viewModel.route {
            case .connectionSetup:
                ConnectionSetupContainerView(
                    dependencies: dependencies,
                    onConnected: viewModel.onConnectionEstablished
                )
            case .main:
                MainTabView(onLogout: viewModel.onLogout)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.route)
        .overlay(alignment: .top) {
            if let message = viewModel.sourceAuthMessage {
                SourceAuthBanner(message: message) {
                    viewModel.sourceAuthMessage = nil
                }
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.sourceAuthMessage)
        .onReceive(NotificationCenter.default.publisher(for: AppNotification.sourceUnauthorized)) { note in
            let raw = note.userInfo?[AppNotification.UserInfoKey.sourceId] as? String
            viewModel.handleSourceUnauthorized(sourceIdRaw: raw)
        }
    }
}

private struct SourceAuthBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.slash.fill")
            Text(message)
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
            Button("OK", action: onDismiss)
                .font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.orange.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
    }
}

/// Держит ViewModel в @State, чтобы он не пересоздавался при каждом render RootView.
private struct ConnectionSetupContainerView: View {
    let dependencies: AppDependencies
    let onConnected: () -> Void

    @State private var viewModel: ConnectionSetupViewModel

    init(
        dependencies: AppDependencies,
        onConnected: @escaping () -> Void
    ) {
        self.dependencies = dependencies
        self.onConnected = onConnected
        _viewModel = State(initialValue: ConnectionSetupViewModel(dependencies: dependencies))
    }

    var body: some View {
        ConnectionSetupView(viewModel: viewModel, onConnected: onConnected)
    }
}

#Preview {
    let dependencies = AppDependencies()
    RootView(viewModel: RootViewModel(dependencies: dependencies))
        .environment(dependencies)
}

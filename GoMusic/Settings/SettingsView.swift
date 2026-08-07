import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    let onLogout: () -> Void
    var onAddSource: (() -> Void)?

    var body: some View {
        NavigationStack {
            Form {
                Section("Libraries") {
                    ForEach(viewModel.profiles) { profile in
                        SourceRow(
                            profile: profile,
                            isActive: profile.id == viewModel.activeSourceId,
                            onActivate: {
                                Task { await viewModel.setActive(profile) }
                            },
                            onRemove: {
                                Task {
                                    let shouldLogout = await viewModel.remove(profile)
                                    if shouldLogout {
                                        onLogout()
                                    }
                                }
                            }
                        )
                    }

                    if let onAddSource {
                        Button {
                            onAddSource()
                        } label: {
                            Label("Add Library (QR or URL)", systemImage: "plus.circle.fill")
                        }
                    }
                }

                Section("Active Server") {
                    TextField("Display Name", text: $viewModel.displayNameForActive)

                    TextField("Server URL", text: $viewModel.serverURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField("Bearer Token", text: $viewModel.bearerToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("Save / Update Active") {
                        Task { await viewModel.saveSettings() }
                    }

                    Button {
                        Task { await viewModel.testConnection() }
                    } label: {
                        HStack {
                            Text("Test Connection")
                            Spacer()
                            if viewModel.isTestingConnection {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(viewModel.isTestingConnection)
                }

                if viewModel.canRescan {
                    Section("Library") {
                        Button {
                            Task { await viewModel.rescanLibrary() }
                        } label: {
                            HStack {
                                Text("Rescan Library")
                                Spacer()
                                if viewModel.isRescanning {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(viewModel.isRescanning)
                    }
                }

                Section("Cache") {
                    LabeledContent("Total Cache", value: viewModel.cacheSizeText)
                    Button("Clear All Cache", role: .destructive) {
                        Task { await viewModel.clearAllCache() }
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: viewModel.appVersion)
                }

                Section("Developer") {
                    NavigationLink("Debug Log") {
                        DebugLogView()
                    }
                    Text("Shows thread/queue for each player step. Last line before a crash points to the cause.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button("Disconnect All", role: .destructive) {
                        onLogout()
                    }
                }
            }
            .navigationTitle("Settings")
            .scrollContentBackground(.hidden)
            .background(VinylTheme.void.ignoresSafeArea())
            .toolbarBackground(VinylTheme.void, for: .navigationBar)
            .preferredColorScheme(.dark)
            .disabled(viewModel.isSwitchingSource)
            .task {
                viewModel.reloadFromStore()
                await viewModel.refreshCacheSize()
            }
            .onReceive(NotificationCenter.default.publisher(for: AppNotification.activeSourceDidChange)) { _ in
                viewModel.reloadFromStore()
            }
            .overlay(alignment: .bottom) {
                if let message = viewModel.statusMessage {
                    StatusToast(message: message, isError: viewModel.isError)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: viewModel.statusMessage)
        }
    }
}

private struct SourceRow: View {
    let profile: ServerProfile
    let isActive: Bool
    let onActivate: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayName.isEmpty ? profile.hostLabel : profile.displayName)
                        .font(.body.weight(.semibold))
                    Text(profile.baseURL.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if isActive {
                    Text("Active")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(VinylTheme.champagne)
                }
            }

            HStack(spacing: 8) {
                statusBadge
                Spacer()
                if !isActive {
                    Button("Use", action: onActivate)
                        .font(.caption.weight(.semibold))
                }
                Button("Remove", role: .destructive, action: onRemove)
                    .font(.caption.weight(.semibold))
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch profile.lastError {
        case .unauthorized:
            Label("Needs new QR", systemImage: "key.slash")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
        case .offline:
            Label("Unavailable", systemImage: "wifi.slash")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        case nil:
            if profile.lastReachableAt != nil {
                Label("OK", systemImage: "checkmark.circle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.green)
            }
        }
    }
}

private struct StatusToast: View {
    let message: String
    let isError: Bool

    var body: some View {
        Label(message, systemImage: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? Color.red : Color.green, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }
}

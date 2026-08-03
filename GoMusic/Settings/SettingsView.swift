import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    let onLogout: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Server URL", text: $viewModel.serverURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField("Bearer Token", text: $viewModel.bearerToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("Save Settings") {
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
                    Button("Disconnect", role: .destructive) {
                        onLogout()
                    }
                }
            }
            .navigationTitle("Settings")
            .scrollContentBackground(.hidden)
            .background(VinylTheme.void.ignoresSafeArea())
            .toolbarBackground(VinylTheme.void, for: .navigationBar)
            .preferredColorScheme(.dark)
            .task {
                await viewModel.refreshCacheSize()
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

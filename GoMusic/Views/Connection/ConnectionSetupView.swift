import SwiftUI

struct ConnectionSetupView: View {
    @Bindable var viewModel: ConnectionSetupViewModel
    let onConnected: () -> Void

    @FocusState private var focusedField: Field?
    @State private var isShowingQRScanner = false

    private enum Field: Hashable {
        case serverURL
        case token
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        isShowingQRScanner = true
                    } label: {
                        Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(viewModel.isConnecting)
                    .tint(VinylTheme.champagne)
                } footer: {
                    Text("Scan the QR code from your GoMusic server to connect instantly.")
                }

                Section {
                    TextField("https://192.168.1.10:8080", text: $viewModel.serverURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($focusedField, equals: .serverURL)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .token }

                    SecureField("Bearer Token", text: $viewModel.bearerToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .token)
                        .submitLabel(.go)
                        .onSubmit { connect() }
                } header: {
                    Text("Manual Setup")
                } footer: {
                    Text("Or enter your Go backend address and API token manually.")
                }

                if let errorMessage = viewModel.errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }

                Section {
                    Button {
                        connect()
                    } label: {
                        HStack {
                            Spacer()
                            if viewModel.isConnecting {
                                ProgressView()
                                    .padding(.trailing, 8)
                            }
                            Text(viewModel.isConnecting ? "Connecting…" : "Connect")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(!viewModel.canConnect)
                }
            }
            .navigationTitle("Connect")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $isShowingQRScanner) {
                QRCodeScannerSheet { payload in
                    Task {
                        let success = await viewModel.connectFromQRCode(payload)
                        if success {
                            onConnected()
                        }
                    }
                }
            }
        }
    }

    private func connect() {
        Task {
            let success = await viewModel.connect()
            if success {
                onConnected()
            }
        }
    }
}

#Preview {
    ConnectionSetupView(
        viewModel: ConnectionSetupViewModel(
            settingsRepository: SettingsRepository(
                settingsService: SettingsService(),
                keychainService: KeychainService()
            ),
            apiClient: APIClient(
                settingsRepository: SettingsRepository(
                    settingsService: SettingsService(),
                    keychainService: KeychainService()
                )
            )
        ),
        onConnected: {}
    )
}

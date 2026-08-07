import SwiftUI

@main
struct GoMusicApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let dependencies = AppServices.shared

    var body: some Scene {
        WindowGroup {
            RootView(viewModel: RootViewModel(dependencies: dependencies))
                .environment(dependencies)
        }
    }
}

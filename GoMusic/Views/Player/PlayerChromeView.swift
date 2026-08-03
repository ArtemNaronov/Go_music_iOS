import SwiftUI

/// In-hierarchy Now Playing host — enables matchedGeometry expand/collapse with the dock disc.
struct NowPlayingOverlayHost: View {
    let playerService: PlayerService
    var vinylNamespace: Namespace.ID

    @Bindable private var chrome: PlayerChromeState

    init(playerService: PlayerService, vinylNamespace: Namespace.ID) {
        self.playerService = playerService
        self.vinylNamespace = vinylNamespace
        _chrome = Bindable(playerService.chrome)
    }

    var body: some View {
        ZStack {
            if chrome.isNowPlayingPresented {
                NowPlayingView(playerService: playerService, vinylNamespace: vinylNamespace)
                    .environment(playerService.state)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)),
                            removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom))
                        )
                    )
                    .zIndex(1)
            }
        }
        .animation(VinylTheme.discSpring, value: chrome.isNowPlayingPresented)
        .allowsHitTesting(chrome.isNowPlayingPresented)
    }
}

/// Legacy chrome removed — mini disc lives in the floating dock.
struct PlayerChromeView: View {
    let playerService: PlayerService

    var body: some View {
        EmptyView()
            .environment(playerService.state)
    }
}

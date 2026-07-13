import SwiftUI

/// Мини-плеер внизу экрана.
struct PlayerChromeView: View {
    let playerService: PlayerService

    var body: some View {
        MiniPlayerView(playerService: playerService)
            .environment(playerService.state)
    }
}

/// Sheet Now Playing — отдельное состояние, без auto-present.
struct NowPlayingSheetHost: View {
    let playerService: PlayerService

    @Bindable private var chrome: PlayerChromeState

    init(playerService: PlayerService) {
        self.playerService = playerService
        _chrome = Bindable(playerService.chrome)
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .sheet(isPresented: $chrome.isNowPlayingPresented) {
                NowPlayingView(playerService: playerService)
                    .environment(playerService.state)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
    }
}

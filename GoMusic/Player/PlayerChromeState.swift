import Foundation
import Observation

/// Состояние sheet Now Playing — отдельно от PlayerState,
/// чтобы обложка и isPlaying не пересоздавали модальное окно.
@Observable
@MainActor
final class PlayerChromeState {
    var isNowPlayingPresented = false
}

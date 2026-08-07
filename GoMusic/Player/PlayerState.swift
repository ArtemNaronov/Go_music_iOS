import Foundation
import Observation
import UIKit

/// UI-состояние плеера. Очередь не observable — иначе SwiftUI перерисовывает всё дерево.
@Observable
@MainActor
final class PlayerState {
    private(set) var currentTrack: Track?
    private(set) var isPlaying = false
    private(set) var isShuffled = false
    private(set) var isRadioMode = false
    /// Radio kept alive on downloaded likes while the network is down.
    private(set) var isOfflineRadioFallback = false
    private(set) var radioTitle: String?
    private(set) var radioKind: RadioKind?
    private(set) var radioContextID: String?

    enum RadioKind: Equatable {
        case library
        case station
        case artist
        case seed
        case mood
    }
    private(set) var repeatMode: RepeatMode = .off
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isLoading = false
    private(set) var playbackError: String?
    /// Меняется при подгрузке обложки — один re-render mini-player, без AppDependencies во view.
    private(set) var coverToken: Int = 0

    var hasQueue: Bool { currentTrack != nil }

    @ObservationIgnored private(set) var queue: [Track] = []
    @ObservationIgnored private(set) var currentIndex: Int?
    @ObservationIgnored private(set) var coverImage: UIImage?
    @ObservationIgnored private(set) var coverTrackID: String?

    var displayCoverImage: UIImage? {
        guard let track = currentTrack,
              track.id == coverTrackID else {
            return nil
        }
        return coverImage
    }

    func configureQueue(_ tracks: [Track], startAt index: Int, shuffled: Bool) {
        playbackError = nil
        isShuffled = shuffled
        queue = tracks
        setCurrentIndex(index)
    }

    func setCurrentIndex(_ index: Int?) {
        currentIndex = index
        if let index, queue.indices.contains(index) {
            currentTrack = queue[index]
        } else {
            currentTrack = nil
        }
        resetCover()
    }

    func setQueue(_ tracks: [Track]) {
        queue = tracks
        if let currentIndex, queue.indices.contains(currentIndex) {
            currentTrack = queue[currentIndex]
        }
    }

    func finishPlaybackStart() {
        isLoading = false
        isPlaying = true
    }

    func setIsPlaying(_ value: Bool) { isPlaying = value }
    func setIsShuffled(_ value: Bool) { isShuffled = value }
    func setRadioMode(
        _ value: Bool,
        title: String? = nil,
        kind: RadioKind? = nil,
        contextID: String? = nil
    ) {
        isRadioMode = value
        if value {
            radioTitle = title
            radioKind = kind
            radioContextID = contextID
        } else {
            radioTitle = nil
            radioKind = nil
            radioContextID = nil
            isOfflineRadioFallback = false
        }
    }

    func setOfflineRadioFallback(_ value: Bool) {
        isOfflineRadioFallback = value
    }
    func setRepeatMode(_ mode: RepeatMode) { repeatMode = mode }
    func setCurrentTime(_ time: TimeInterval) { currentTime = time }
    func setDuration(_ value: TimeInterval) { duration = value }
    func setIsLoading(_ value: Bool) { isLoading = value }
    func setPlaybackError(_ message: String?) { playbackError = message }

    func beginTrackLoad(for track: Track) {
        isLoading = true
        playbackError = nil
        currentTime = 0
        duration = DurationNormalizer.seconds(from: track.duration)
        resetCover()
    }

    func applyCover(_ image: UIImage?, for trackID: String) {
        coverImage = image
        coverTrackID = trackID
        coverToken += 1
    }

    func clearSession() {
        queue = []
        currentIndex = nil
        currentTrack = nil
        isPlaying = false
        isShuffled = false
        isRadioMode = false
        isOfflineRadioFallback = false
        radioTitle = nil
        radioKind = nil
        radioContextID = nil
        currentTime = 0
        duration = 0
        isLoading = false
        playbackError = nil
        resetCover()
    }

    private func resetCover() {
        coverImage = nil
        coverTrackID = currentTrack?.id
        coverToken += 1
    }
}

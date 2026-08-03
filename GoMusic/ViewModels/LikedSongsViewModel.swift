import Foundation
import Observation

@Observable
@MainActor
final class LikedSongsViewModel {
    let likedLibrary: LikedLibraryService
    let reachability: NetworkReachability

    @ObservationIgnored
    private let playerService: PlayerService

    init(
        likedLibrary: LikedLibraryService,
        reachability: NetworkReachability,
        playerService: PlayerService
    ) {
        self.likedLibrary = likedLibrary
        self.reachability = reachability
        self.playerService = playerService
    }

    var visibleTracks: [Track] {
        if reachability.isOnline {
            return likedLibrary.tracks
        }
        return likedLibrary.availableOffline()
    }

    var missingDownloadCount: Int {
        likedLibrary.tracks.filter { !likedLibrary.downloadedIDs.contains($0.id) }.count
    }

    var subtitle: String {
        if !reachability.isOnline {
            let count = visibleTracks.count
            return count == 0
                ? "No downloads available offline"
                : "\(count) available offline"
        }
        let total = likedLibrary.tracks.count
        let downloaded = likedLibrary.downloadedIDs.count
        if total == 0 { return "Heart a track while listening" }
        if downloaded == total { return "\(total) songs · all downloaded" }
        return "\(total) songs · \(downloaded) downloaded"
    }

    func refresh() async {
        await likedLibrary.refresh()
    }

    func playAll(shuffled: Bool) {
        let queue = visibleTracks
        guard !queue.isEmpty else { return }
        playerService.play(tracks: queue, startAt: 0, shuffled: shuffled)
        playerService.presentNowPlaying()
    }

    func play(_ track: Track) {
        let queue = visibleTracks
        guard let index = queue.firstIndex(where: { $0.id == track.id }) else { return }
        playerService.play(tracks: queue, startAt: index, shuffled: false)
        playerService.presentNowPlaying()
    }

    func download(_ track: Track) async {
        await likedLibrary.download(track)
    }

    func downloadAllMissing() async {
        await likedLibrary.downloadAllMissing()
    }

    func unlike(_ track: Track) async {
        await likedLibrary.unlike(track)
    }
}

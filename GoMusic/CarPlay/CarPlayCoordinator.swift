import CarPlay
import Foundation

@MainActor
final class CarPlayCoordinator {
    private enum UserInfoKey {
        static let artistID = "artistID"
        static let artistName = "artistName"
        static let albumID = "albumID"
        static let albumTitle = "albumTitle"
        static let page = "page"
        static let artistFilterID = "artistFilterID"
        static let loadMoreKind = "loadMoreKind"
    }

    private enum LoadMoreKind: String {
        case artists
        case albums
        case artistAlbums
    }

    private let interfaceController: CPInterfaceController
    private let musicRepository: MusicRepository
    private let playerService: PlayerService
    private let settingsRepository: SettingsRepository

    private weak var artistsTemplate: CPListTemplate?
    private weak var albumsTemplate: CPListTemplate?

    private var artistsPage = 1
    private var artistsHasMore = false
    private var artistsItems: [CPListItem] = []

    private var albumsPage = 1
    private var albumsHasMore = false
    private var albumsItems: [CPListItem] = []

    init(interfaceController: CPInterfaceController, dependencies: AppDependencies) {
        self.interfaceController = interfaceController
        self.musicRepository = dependencies.musicRepository
        self.playerService = dependencies.playerService
        self.settingsRepository = dependencies.settingsRepository
    }

    func connect() async {
        if settingsRepository.isConfigured {
            let tabBar = CPTabBarTemplate(templates: [
                makeRadioTemplate(),
                await makeStationsTemplate(),
                await makeArtistsTemplate(),
                await makeAlbumsTemplate(),
                CPNowPlayingTemplate.shared
            ])
            try? await interfaceController.setRootTemplate(tabBar, animated: true)
        } else {
            let template = messageTemplate(
                title: "GoMusic",
                message: "Open GoMusic on your iPhone and connect to your server first."
            )
            try? await interfaceController.setRootTemplate(template, animated: true)
        }
    }

    // MARK: - Templates

    private func makeRadioTemplate() -> CPListTemplate {
        let item = CPListItem(text: "Play Radio", detailText: "Shuffle your library")
        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.playerService.startRadio()
                completion()
            }
        }
        return CPListTemplate(title: "Radio", sections: [CPListSection(items: [item])])
    }

    private func makeStationsTemplate() async -> CPListTemplate {
        do {
            let stations = try await musicRepository.fetchStations()
            guard !stations.isEmpty else {
                return messageTemplate(
                    title: "Stations",
                    message: "Stations will appear when your library has tagged music."
                )
            }

            let items = stations.map { station -> CPListItem in
                let item = CPListItem(text: station.title, detailText: station.subtitle)
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        await self?.playerService.startStationRadio(
                            stationID: station.id,
                            title: station.title
                        )
                        completion()
                    }
                }
                return item
            }
            return CPListTemplate(title: "Stations", sections: [CPListSection(items: items)])
        } catch {
            return errorTemplate(title: "Stations", message: error.localizedDescription)
        }
    }

    private func makeArtistsTemplate() async -> CPListTemplate {
        do {
            let response = try await musicRepository.fetchArtists(page: 1)
            artistsPage = 1
            artistsHasMore = response.hasMore
            artistsItems = response.items.map { artistItem(for: $0) }

            let template = CPListTemplate(
                title: "Artists",
                sections: [CPListSection(items: sectionItems(artistsItems, hasMore: artistsHasMore, kind: .artists))]
            )
            artistsTemplate = template
            return template
        } catch {
            return errorTemplate(title: "Artists", message: error.localizedDescription)
        }
    }

    private func makeAlbumsTemplate() async -> CPListTemplate {
        do {
            let response = try await musicRepository.fetchAlbums(page: 1)
            albumsPage = 1
            albumsHasMore = response.hasMore
            albumsItems = response.items.map { albumItem(for: $0) }

            let template = CPListTemplate(
                title: "Albums",
                sections: [CPListSection(items: sectionItems(albumsItems, hasMore: albumsHasMore, kind: .albums))]
            )
            albumsTemplate = template
            return template
        } catch {
            return errorTemplate(title: "Albums", message: error.localizedDescription)
        }
    }

    private func pushAlbums(for item: any CPSelectableListItem) async {
        guard let listItem = item as? CPListItem,
              let artistID = userInfoString(listItem, key: UserInfoKey.artistID),
              let artistName = userInfoString(listItem, key: UserInfoKey.artistName) else {
            return
        }

        do {
            let response = try await musicRepository.fetchAlbums(page: 1, artistID: artistID)
            var items = response.items.map { albumItem(for: $0) }
            if response.hasMore {
                items.append(loadMoreItem(kind: .artistAlbums, page: 1, artistID: artistID))
            }
            let template = CPListTemplate(title: artistName, sections: [CPListSection(items: items)])
            try? await interfaceController.pushTemplate(template, animated: true)
        } catch {
            let template = errorTemplate(title: artistName, message: error.localizedDescription)
            try? await interfaceController.pushTemplate(template, animated: true)
        }
    }

    private func pushTracks(for item: any CPSelectableListItem) async {
        guard let listItem = item as? CPListItem,
              let albumID = userInfoString(listItem, key: UserInfoKey.albumID),
              let albumTitle = userInfoString(listItem, key: UserInfoKey.albumTitle) else {
            return
        }

        let album = Album(
            id: albumID,
            title: albumTitle,
            artistName: userInfoString(listItem, key: UserInfoKey.artistName),
            year: nil,
            trackCount: nil,
            duration: nil,
            hasCover: nil,
            coverURL: nil,
            genres: nil,
            description: nil,
            musicBrainzID: nil,
            metadataStatusRaw: nil
        )

        do {
            let tracks = try await musicRepository.fetchTracksForAlbum(album)
            guard !tracks.isEmpty else {
                let template = messageTemplate(title: albumTitle, message: "No tracks in this album.")
                try? await interfaceController.pushTemplate(template, animated: true)
                return
            }

            let items = tracks.enumerated().map { index, track in
                trackItem(track: track, tracks: tracks, index: index)
            }
            let template = CPListTemplate(title: albumTitle, sections: [CPListSection(items: items)])
            try? await interfaceController.pushTemplate(template, animated: true)
        } catch {
            let template = errorTemplate(title: albumTitle, message: error.localizedDescription)
            try? await interfaceController.pushTemplate(template, animated: true)
        }
    }

    private func loadMore(from item: any CPSelectableListItem) async {
        guard let listItem = item as? CPListItem,
              let kindRaw = userInfoString(listItem, key: UserInfoKey.loadMoreKind),
              let kind = LoadMoreKind(rawValue: kindRaw),
              let pageString = userInfoString(listItem, key: UserInfoKey.page),
              let page = Int(pageString) else {
            return
        }

        switch kind {
        case .artists:
            await loadMoreArtists(afterPage: page)
        case .albums:
            await loadMoreAlbums(afterPage: page)
        case .artistAlbums:
            guard let artistID = userInfoString(listItem, key: UserInfoKey.artistFilterID) else { return }
            await loadMoreArtistAlbums(artistID: artistID, afterPage: page, listItem: listItem)
        }
    }

    private func loadMoreArtists(afterPage page: Int) async {
        do {
            let response = try await musicRepository.fetchArtists(page: page + 1)
            artistsPage = response.page
            artistsHasMore = response.hasMore
            artistsItems.append(contentsOf: response.items.map { artistItem(for: $0) })
            artistsTemplate?.updateSections([
                CPListSection(items: sectionItems(artistsItems, hasMore: artistsHasMore, kind: .artists))
            ])
        } catch {
            PlayerDebugLog.warn("CarPlay artists load more failed: \(error.localizedDescription)", category: "CarPlay")
        }
    }

    private func loadMoreAlbums(afterPage page: Int) async {
        do {
            let response = try await musicRepository.fetchAlbums(page: page + 1)
            albumsPage = response.page
            albumsHasMore = response.hasMore
            albumsItems.append(contentsOf: response.items.map { albumItem(for: $0) })
            albumsTemplate?.updateSections([
                CPListSection(items: sectionItems(albumsItems, hasMore: albumsHasMore, kind: .albums))
            ])
        } catch {
            PlayerDebugLog.warn("CarPlay albums load more failed: \(error.localizedDescription)", category: "CarPlay")
        }
    }

    private func loadMoreArtistAlbums(artistID: String, afterPage page: Int, listItem: CPListItem) async {
        guard let template = interfaceController.topTemplate as? CPListTemplate else { return }

        do {
            let response = try await musicRepository.fetchAlbums(page: page + 1, artistID: artistID)
            var existing = template.sections.first?.items.compactMap { $0 as? CPListItem } ?? []
            existing.removeAll { userInfoString($0, key: UserInfoKey.loadMoreKind) != nil }
            existing.append(contentsOf: response.items.map { albumItem(for: $0) })
            if response.hasMore {
                existing.append(loadMoreItem(kind: .artistAlbums, page: response.page, artistID: artistID))
            }
            template.updateSections([CPListSection(items: existing)])
        } catch {
            PlayerDebugLog.warn("CarPlay artist albums load more failed: \(error.localizedDescription)", category: "CarPlay")
        }
    }

    // MARK: - Items

    private func sectionItems(
        _ items: [CPListItem],
        hasMore: Bool,
        kind: LoadMoreKind
    ) -> [CPListItem] {
        guard hasMore else { return items }
        let page: Int
        switch kind {
        case .artists: page = artistsPage
        case .albums: page = albumsPage
        case .artistAlbums: page = 1
        }
        return items + [loadMoreItem(kind: kind, page: page)]
    }

    private func loadMoreItem(kind: LoadMoreKind, page: Int, artistID: String? = nil) -> CPListItem {
        let item = CPListItem(text: "Load More…", detailText: nil)
        var info: [String: Any] = [
            UserInfoKey.loadMoreKind: kind.rawValue,
            UserInfoKey.page: String(page)
        ]
        if let artistID {
            info[UserInfoKey.artistFilterID] = artistID
        }
        item.userInfo = info
        item.handler = { [weak self] item, completion in
            Task { @MainActor in
                await self?.loadMore(from: item)
                completion()
            }
        }
        return item
    }

    private func artistItem(for artist: Artist) -> CPListItem {
        let item = CPListItem(
            text: artist.name,
            detailText: albumCountLabel(for: artist)
        )
        item.userInfo = [
            UserInfoKey.artistID: artist.id,
            UserInfoKey.artistName: artist.name
        ]
        item.handler = { [weak self] item, completion in
            Task { @MainActor in
                await self?.pushAlbums(for: item)
                completion()
            }
        }
        return item
    }

    private func albumItem(for album: Album) -> CPListItem {
        let item = CPListItem(text: album.title, detailText: albumSubtitle(for: album))
        var info: [String: Any] = [
            UserInfoKey.albumID: album.id,
            UserInfoKey.albumTitle: album.title
        ]
        if let artistName = album.artistName {
            info[UserInfoKey.artistName] = artistName
        }
        item.userInfo = info
        item.handler = { [weak self] item, completion in
            Task { @MainActor in
                await self?.pushTracks(for: item)
                completion()
            }
        }
        return item
    }

    private func trackItem(track: Track, tracks: [Track], index: Int) -> CPListItem {
        let item = CPListItem(
            text: track.title,
            detailText: track.artistName ?? "Unknown Artist"
        )
        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.playerService.play(tracks: tracks, startAt: index, shuffled: false)
                completion()
            }
        }
        return item
    }

    private func albumCountLabel(for artist: Artist) -> String {
        guard let count = artist.albumCount else { return "Albums" }
        return "\(count) albums"
    }

    private func albumSubtitle(for album: Album) -> String {
        var parts: [String] = []
        if let artist = album.artistName, !artist.isEmpty {
            parts.append(artist)
        }
        if let count = album.trackCount {
            parts.append("\(count) tracks")
        }
        return parts.isEmpty ? "Album" : parts.joined(separator: " · ")
    }

    private func messageTemplate(title: String, message: String) -> CPListTemplate {
        let item = CPListItem(text: message, detailText: nil)
        return CPListTemplate(title: title, sections: [CPListSection(items: [item])])
    }

    private func errorTemplate(title: String, message: String) -> CPListTemplate {
        messageTemplate(title: title, message: message)
    }

    private func userInfoString(_ item: CPListItem, key: String) -> String? {
        guard let info = item.userInfo as? [String: Any] else { return nil }
        return info[key] as? String
    }
}

import Foundation

final class MusicRepository: Sendable {
    private let apiClient: APIClient
    private let historyStore: LocalHistoryStore
    private let pageSize: Int

    private let cache = MusicRepositoryCache()
    private let llmHealthTTL: TimeInterval = 5 * 60

    init(
        apiClient: APIClient,
        historyStore: LocalHistoryStore = LocalHistoryStore(),
        pageSize: Int = 30
    ) {
        self.apiClient = apiClient
        self.historyStore = historyStore
        self.pageSize = pageSize
    }

    func fetchArtists(page: Int, search: String? = nil) async throws -> PaginatedResponse<Artist> {
        try await apiClient.request(
            .artists(page: page, limit: pageSize, search: normalizedSearch(search))
        )
    }

    func fetchAlbums(
        page: Int,
        artistID: String? = nil,
        search: String? = nil
    ) async throws -> PaginatedResponse<Album> {
        try await apiClient.request(
            .albums(page: page, limit: pageSize, artistID: artistID, search: normalizedSearch(search))
        )
    }

    func fetchAlbum(id: String) async throws -> Album {
        try await apiClient.request(.album(id: id))
    }

    func fetchTracksForAlbum(_ album: Album) async throws -> [Track] {
        if let cached = await cache.albumTracks(forAlbumID: album.id) {
            return cached
        }

        let tracks: [Track] = try await apiClient.requestArray(.albumTracks(albumID: album.id))
        await cache.setAlbumTracks(tracks, forAlbumID: album.id)
        return tracks
    }

    func fetchTracks(
        page: Int,
        sort: String? = nil,
        filter: String? = nil,
        search: String? = nil,
        albumID: String? = nil,
        artistID: String? = nil,
        limit: Int? = nil
    ) async throws -> PaginatedResponse<Track> {
        try await apiClient.request(
            .tracks(
                page: page,
                limit: limit ?? pageSize,
                sort: sort,
                filter: filter,
                search: normalizedSearch(search),
                albumID: albumID,
                artistID: artistID
            )
        )
    }

    func fetchTrack(id: String) async throws -> Track {
        try await apiClient.request(.track(id: id))
    }

    func fetchRadio(query: RadioQuery = RadioQuery()) async throws -> RadioResponse {
        var normalized = query
        normalized.limit = min(max(query.limit, 1), 50)
        return try await apiClient.request(.radio(normalized))
    }

    func fetchRadio(limit: Int = 20, exclude: [String] = []) async throws -> RadioResponse {
        try await fetchRadio(query: RadioQuery(limit: limit, exclude: exclude))
    }

    func fetchStations() async throws -> [Station] {
        let response: StationsResponse = try await apiClient.request(.stations)
        return response.items
    }

    /// `true`, если `GET /api/llm/health` отвечает успешно. Кэш ~5 минут.
    func isLLMAvailable(forceRefresh: Bool = false) async -> Bool {
        if !forceRefresh, let cached = await cache.llmHealth(ttl: llmHealthTTL) {
            return cached
        }

        let available: Bool
        do {
            let response: LLMHealthResponse = try await apiClient.request(.llmHealth)
            available = response.isHealthy
        } catch {
            do {
                _ = try await apiClient.requestData(.llmHealth)
                available = true
            } catch {
                available = false
            }
        }

        await cache.setLLMHealth(available)
        return available
    }

    func search(query: String, limit: Int = 20) async throws -> SearchResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchResponse(query: nil, artists: [], albums: [], tracks: [])
        }
        return try await apiClient.request(.search(query: trimmed, limit: min(max(limit, 1), 50)))
    }

    func fetchLibraryTrackCount() async throws -> Int {
        let response = try await fetchRadio(limit: 1)
        return response.totalAvailable
    }

    func fetchRecentlyAddedTracks(limit: Int = 10) async throws -> [Track] {
        let response: PaginatedResponse<Track> = try await apiClient.request(
            .tracks(
                page: 1,
                limit: limit,
                sort: "-modified_at",
                filter: nil,
                search: nil,
                albumID: nil,
                artistID: nil
            )
        )
        return response.items
    }

    func fetchRecentlyPlayedTracks(limit: Int = 10) async throws -> [Track] {
        historyStore.recentlyPlayed(limit: limit)
    }

    func fetchRandomAlbums(limit: Int = 10) async throws -> [Album] {
        let response: PaginatedResponse<Album> = try await apiClient.request(
            .albums(page: 1, limit: 50, artistID: nil, search: nil)
        )
        return Array(response.items.shuffled().prefix(limit))
    }

    func fetchAllAlbums() async throws -> [Album] {
        var page = 1
        var all: [Album] = []
        while true {
            let response: PaginatedResponse<Album> = try await apiClient.request(
                .albums(page: page, limit: 100, artistID: nil, search: nil)
            )
            all.append(contentsOf: response.items)
            guard response.hasMore else { break }
            page += 1
        }
        return all
    }

    func album(matchingTitle title: String) async -> Album? {
        let albums = (try? await fetchAllAlbums()) ?? []
        return albums.first {
            $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame
        }
    }

    func about() async throws -> ServerAbout {
        try await apiClient.about()
    }

    func pingServer() async throws -> ServerAbout? {
        try await apiClient.pingServer()
    }

    func invalidateCache() async {
        await cache.clear()
    }

    func rescanLibrary() async throws -> RescanResponse {
        let response = try await apiClient.rescanLibrary()
        await cache.clear()
        return response
    }

    func testConnection() async throws {
        try await apiClient.testConnection()
    }

    // MARK: - Private

    private func normalizedSearch(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Cache

private actor MusicRepositoryCache {
    private var albumTracksCache: [String: [Track]] = [:]
    private var llmHealthCache: (value: Bool, at: Date)?

    func albumTracks(forAlbumID albumID: String) -> [Track]? { albumTracksCache[albumID] }

    func setAlbumTracks(_ tracks: [Track], forAlbumID albumID: String) {
        albumTracksCache[albumID] = tracks
    }

    func llmHealth(ttl: TimeInterval) -> Bool? {
        guard let cache = llmHealthCache,
              Date().timeIntervalSince(cache.at) < ttl else {
            return nil
        }
        return cache.value
    }

    func setLLMHealth(_ value: Bool) {
        llmHealthCache = (value, Date())
    }

    func clear() {
        albumTracksCache = [:]
        llmHealthCache = nil
    }
}

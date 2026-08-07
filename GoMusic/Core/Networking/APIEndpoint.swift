import Foundation

enum APIEndpoint {
    case artists(page: Int, limit: Int, search: String?)
    case albums(page: Int, limit: Int, artistID: String?, search: String?)
    case album(id: String)
    case albumTracks(albumID: String)
    case tracks(
        page: Int,
        limit: Int,
        sort: String?,
        filter: String?,
        search: String?,
        albumID: String?,
        artistID: String?
    )
    case track(id: String)
    case trackStream(id: String)
    case trackCover(id: String)
    case albumCover(albumID: String)
    case search(query: String, limit: Int)
    case stations
    case radio(RadioQuery)
    case llmHealth
    case rescan
    case about

    var path: String {
        switch self {
        case .artists:
            "/api/artists"
        case .albums:
            "/api/albums"
        case .album(let id):
            "/api/albums/\(id)"
        case .albumTracks(let albumID):
            "/api/albums/\(albumID)/tracks"
        case .tracks:
            "/api/tracks"
        case .track(let id):
            "/api/tracks/\(id)"
        case .trackStream(let id):
            "/api/tracks/\(id)/stream"
        case .trackCover(let id):
            "/api/tracks/\(id)/cover"
        case .albumCover(let albumID):
            "/api/albums/\(albumID)/cover"
        case .search:
            "/api/search"
        case .stations:
            "/api/stations"
        case .radio:
            "/api/radio"
        case .llmHealth:
            "/api/llm/health"
        case .rescan:
            "/api/rescan"
        case .about:
            "/api/about"
        }
    }

    var method: HTTPMethod {
        switch self {
        case .rescan:
            .post
        default:
            .get
        }
    }

    var queryItems: [URLQueryItem] {
        switch self {
        case .artists(let page, let limit, let search):
            return paginationItems(page: page, limit: limit, search: search)

        case .albums(let page, let limit, let artistID, let search):
            var items = paginationItems(page: page, limit: limit, search: search)
            if let artistID, !artistID.isEmpty {
                items.append(URLQueryItem(name: "artist_id", value: artistID))
            }
            return items

        case .tracks(let page, let limit, let sort, let filter, let search, let albumID, let artistID):
            var items = paginationItems(page: page, limit: limit, search: search)
            if let sort, !sort.isEmpty {
                items.append(URLQueryItem(name: "sort", value: sort))
            }
            if let filter, !filter.isEmpty {
                items.append(URLQueryItem(name: "filter", value: filter))
            }
            if let albumID, !albumID.isEmpty {
                items.append(URLQueryItem(name: "album_id", value: albumID))
            }
            if let artistID, !artistID.isEmpty {
                items.append(URLQueryItem(name: "artist_id", value: artistID))
            }
            return items

        case .search(let query, let limit):
            return [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "limit", value: String(limit))
            ]

        case .radio(let query):
            var items = [URLQueryItem(name: "limit", value: String(query.limit))]
            if !query.exclude.isEmpty {
                items.append(URLQueryItem(name: "exclude", value: query.exclude.joined(separator: ",")))
            }
            if let artistID = query.artistID, !artistID.isEmpty {
                items.append(URLQueryItem(name: "artist_id", value: artistID))
            }
            if let station = query.station, !station.isEmpty {
                items.append(URLQueryItem(name: "station", value: station))
            }
            if let seed = query.seed, !seed.isEmpty {
                items.append(URLQueryItem(name: "seed", value: seed))
            }
            if let mood = query.mood?.trimmingCharacters(in: .whitespacesAndNewlines), !mood.isEmpty {
                items.append(URLQueryItem(name: "mood", value: mood))
            }
            return items

        default:
            return []
        }
    }

    private func paginationItems(page: Int, limit: Int, search: String?) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let search, !search.isEmpty {
            items.append(URLQueryItem(name: "search", value: search))
        }
        return items
    }
}

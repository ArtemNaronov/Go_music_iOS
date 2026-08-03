import Foundation

struct Artist: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let albumCount: Int?
    let trackCount: Int?

    enum CodingKeys: String, CodingKey {
        case id = "artist"
        case name
        case albumCount = "album_count"
        case trackCount = "track_count"
    }

    static func == (lhs: Artist, rhs: Artist) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum MetadataStatus: String, Codable, Sendable {
    case pending
    case success
    case failed
    case skipped
}

struct Album: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String?
    let year: Int?
    let trackCount: Int?
    let duration: TimeInterval?
    let hasCover: Bool?
    let coverURL: String?
    let genres: [String]?
    let description: String?
    let musicBrainzID: String?
    /// Сырое значение с бэка — неизвестные статусы не ломают decode.
    let metadataStatusRaw: String?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case artistName = "artist"
        case year
        case trackCount = "track_count"
        case duration
        case hasCover = "has_cover"
        case coverURL = "cover_url"
        case genres
        case description
        case musicBrainzID = "musicbrainz_id"
        case metadataStatusRaw = "metadata_status"
    }

    static func == (lhs: Album, rhs: Album) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    var metadataStatus: MetadataStatus? {
        metadataStatusRaw.flatMap(MetadataStatus.init(rawValue:))
    }

    var isMetadataPending: Bool {
        metadataStatus == .pending
    }

    var displayGenres: [String] {
        (genres ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Год из API или из префикса названия альбома (например «2003 - …»).
    var displayYear: Int? {
        if let year, (1900...2100).contains(year) { return year }
        guard let first = title.split(separator: " ").first,
              let parsed = Int(first),
              (1900...2100).contains(parsed) else {
            return nil
        }
        return parsed
    }
}

struct RescanResponse: Decodable, Sendable {
    let tracksFound: Int?
    let duration: TimeInterval?

    enum CodingKeys: String, CodingKey {
        case tracksFound = "tracks_found"
        case duration
    }
}

struct APIErrorResponse: Decodable, Sendable {
    let error: Bool?
    let message: String?
}

struct Track: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String?
    let albumTitle: String?
    let duration: TimeInterval?
    let hasCover: Bool?
    let size: Int64?
    let format: String?
    let modifiedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case artistName = "artist"
        case albumTitle = "album"
        case duration
        case hasCover = "has_cover"
        case size
        case format
        case modifiedAt = "modified_at"
    }

    static func == (lhs: Track, rhs: Track) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    var addedAt: Date? { modifiedAt }
    var lastPlayedAt: Date? { nil }
}

struct Station: Identifiable, Decodable, Hashable, Sendable {
    let id: String
    let name: String
    let kind: String?
    let description: String?
    let trackCount: Int?

    var title: String { name }

    var subtitle: String? {
        if let description, !description.isEmpty {
            return description
        }
        if let trackCount {
            return "\(trackCount) tracks"
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case description
        case trackCount = "track_count"
    }

    static func == (lhs: Station, rhs: Station) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct RadioResponse: Codable, Sendable {
    let items: [Track]
    let totalAvailable: Int
    let returned: Int
    /// Например `"llm"` для mood-радио.
    let source: String?
    let mood: String?

    enum CodingKeys: String, CodingKey {
        case items
        case totalAvailable = "total_available"
        case returned
        case source
        case mood
    }

    var isLLMSourced: Bool {
        source?.lowercased() == "llm"
    }
}

struct StationsResponse: Decodable, Sendable {
    let items: [Station]
}

struct SearchResponse: Codable, Sendable {
    let query: String?
    let artists: [Artist]
    let albums: [Album]
    let tracks: [Track]
}

struct LLMHealthResponse: Decodable, Sendable {
    let ok: Bool?
    let available: Bool?
    let status: String?
    let model: String?
    let message: String?
    let error: String?

    var isHealthy: Bool {
        if let ok { return ok }
        if let available { return available }
        if let status {
            let normalized = status.lowercased()
            return normalized == "ok" || normalized == "healthy" || normalized == "up" || normalized == "ready"
        }
        // HTTP 200 без явного флага — считаем доступным.
        return error == nil
    }
}

struct RadioQuery: Sendable, Equatable {
    var limit: Int = 20
    var exclude: [String] = []
    var artistID: String?
    var station: String?
    var seed: String?
    /// Mood-радио через LLM, например «спокойный вечер».
    var mood: String?
}

struct PaginatedResponse<T: Codable & Sendable>: Codable, Sendable {
    let items: [T]
    let page: Int
    let limit: Int
    let total: Int
    let totalPages: Int?

    var hasMore: Bool {
        if let totalPages {
            return page < totalPages
        }
        return page * limit < total
    }

    enum CodingKeys: String, CodingKey {
        case items
        case page
        case limit
        case total
        case totalPages = "total_pages"
    }
}

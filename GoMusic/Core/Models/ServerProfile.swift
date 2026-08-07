import Foundation

enum SourceError: String, Codable, Sendable {
    case offline
    case unauthorized
}

struct ServerProfile: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var displayName: String
    var baseURL: URL
    var inviteID: String?
    var createdAt: Date
    var lastUsedAt: Date
    var lastReachableAt: Date?
    var lastError: SourceError?

    var hostLabel: String {
        baseURL.host() ?? baseURL.absoluteString
    }
}

struct TrackRef: Hashable, Codable, Sendable {
    let sourceId: UUID
    let trackId: String
}

struct ServerAbout: Decodable, Sendable, Equatable {
    let name: String?
    let version: String?
    let libraryTrackCount: Int?
    let serverTime: Date?

    enum CodingKeys: String, CodingKey {
        case name
        case version
        case libraryTrackCount = "library_track_count"
        case serverTime = "server_time"
    }
}

extension ServerProfile {
    static func make(
        displayName: String,
        baseURL: URL,
        inviteID: String? = nil,
        now: Date = Date()
    ) -> ServerProfile {
        ServerProfile(
            id: UUID(),
            displayName: displayName,
            baseURL: baseURL,
            inviteID: inviteID,
            createdAt: now,
            lastUsedAt: now,
            lastReachableAt: nil,
            lastError: nil
        )
    }
}

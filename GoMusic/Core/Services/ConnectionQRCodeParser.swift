import Foundation

enum ConnectionQRCodeParser {
    enum ParseError: LocalizedError {
        case invalidFormat
        case missingURL
        case missingToken
        case invalidURL

        var errorDescription: String? {
            switch self {
            case .invalidFormat:
                "QR code is not a valid GoMusic connection code."
            case .missingURL:
                "QR code is missing the server address."
            case .missingToken:
                "QR code is missing the API token."
            case .invalidURL:
                "QR code contains an invalid server address."
            }
        }
    }

    static func parse(_ payload: String) throws -> ConnectionSettings {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError.invalidFormat }

        if trimmed.lowercased().hasPrefix("gomusic://") {
            return try parseGoMusicURL(trimmed)
        }

        if trimmed.hasPrefix("{") {
            return try parseJSON(trimmed)
        }

        if let settings = try? parseHTTPURLWithToken(trimmed) {
            return settings
        }

        throw ParseError.invalidFormat
    }

    private static func parseGoMusicURL(_ string: String) throws -> ConnectionSettings {
        guard let components = URLComponents(string: string) else {
            throw ParseError.invalidFormat
        }

        let query = queryDictionary(from: components)
        guard let urlString = query["url"] ?? query["server"] ?? query["server_url"], !urlString.isEmpty else {
            throw ParseError.missingURL
        }
        guard let token = query["token"] ?? query["bearer_token"], !token.isEmpty else {
            throw ParseError.missingToken
        }
        guard let serverURL = URL.normalizedSource(from: urlString) else {
            throw ParseError.invalidURL
        }

        let name = query["name"]
        let inviteID = query["invite_id"] ?? query["inviteid"]
        return ConnectionSettings(
            serverURL: serverURL,
            bearerToken: token,
            displayName: name,
            inviteID: inviteID
        )
    }

    private static func parseJSON(_ string: String) throws -> ConnectionSettings {
        let data = Data(string.utf8)
        let payload = try JSONDecoder().decode(QRPayload.self, from: data)

        guard let urlString = payload.resolvedURL, !urlString.isEmpty else {
            throw ParseError.missingURL
        }
        guard let token = payload.resolvedToken, !token.isEmpty else {
            throw ParseError.missingToken
        }
        guard let serverURL = URL.normalizedSource(from: urlString) else {
            throw ParseError.invalidURL
        }

        return ConnectionSettings(
            serverURL: serverURL,
            bearerToken: token,
            displayName: payload.name,
            inviteID: payload.inviteID
        )
    }

    private static func parseHTTPURLWithToken(_ string: String) throws -> ConnectionSettings {
        guard var components = URLComponents(string: string),
              components.host != nil,
              let queryItems = components.queryItems else {
            throw ParseError.invalidFormat
        }

        guard let tokenItem = queryItems.first(where: { $0.name.lowercased() == "token" }),
              let token = tokenItem.value,
              !token.isEmpty else {
            throw ParseError.missingToken
        }

        let name = queryItems.first { $0.name.lowercased() == "name" }?.value
        let inviteID = queryItems.first {
            let key = $0.name.lowercased()
            return key == "invite_id" || key == "inviteid"
        }?.value

        components.queryItems = nil
        guard let serverURL = URL.normalizedSource(from: components.string ?? string) else {
            throw ParseError.invalidURL
        }

        return ConnectionSettings(
            serverURL: serverURL,
            bearerToken: token,
            displayName: name,
            inviteID: inviteID
        )
    }

    private static func queryDictionary(from components: URLComponents) -> [String: String] {
        var result: [String: String] = [:]
        for item in components.queryItems ?? [] {
            guard let value = item.value else { continue }
            result[item.name.lowercased()] = value
        }
        return result
    }
}

private struct QRPayload: Decodable {
    let url: String?
    let server: String?
    let serverURL: String?
    let token: String?
    let bearerToken: String?
    let name: String?
    let inviteID: String?

    enum CodingKeys: String, CodingKey {
        case url
        case server
        case serverURL = "server_url"
        case token
        case bearerToken = "bearer_token"
        case name
        case inviteID = "invite_id"
    }

    var resolvedURL: String? {
        url ?? server ?? serverURL
    }

    var resolvedToken: String? {
        token ?? bearerToken
    }
}

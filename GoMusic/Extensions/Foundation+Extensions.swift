import Foundation

extension URL {
    /// Нормализует введённый пользователем URL: добавляет схему, убирает trailing slash.
    static func normalized(from string: String) -> URL? {
        normalizedSource(from: string)
    }

    /// Stricter normalize for multi-source upsert dedupe.
    static func normalizedSource(from string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var normalized = trimmed
        if !normalized.contains("://") {
            normalized = "http://\(normalized)"
        }

        guard var components = URLComponents(string: normalized) else { return nil }
        components.fragment = nil
        components.query = nil
        components.user = nil
        components.password = nil

        if let host = components.host {
            components.host = host.lowercased()
        }

        if components.scheme?.lowercased() == "http", components.port == 80 {
            components.port = nil
        }
        if components.scheme?.lowercased() == "https", components.port == 443 {
            components.port = nil
        }

        while components.path.hasSuffix("/") {
            components.path = String(components.path.dropLast())
        }

        // Prefer origin-only for library servers.
        if components.path == "/" {
            components.path = ""
        }

        return components.url
    }

    /// Identity key for upsert (scheme + host + port + path).
    var sourceIdentityKey: String {
        var components = URLComponents(url: self, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        components?.query = nil
        components?.user = nil
        components?.password = nil
        if let host = components?.host {
            components?.host = host.lowercased()
        }
        while let path = components?.path, path.hasSuffix("/") {
            components?.path = String(path.dropLast())
        }
        return components?.url?.absoluteString.lowercased() ?? absoluteString.lowercased()
    }
}

extension JSONDecoder {
    // ISO8601DateFormatter не Sendable; после однократной настройки используем только date(from:).
    nonisolated(unsafe) private static let iso8601WithFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let iso8601WithoutFractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static var apiDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)

            if let date = iso8601WithFractionalSeconds.date(from: value) {
                return date
            }
            if let date = iso8601WithoutFractionalSeconds.date(from: value) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid date: \(value)"
            )
        }
        return decoder
    }
}

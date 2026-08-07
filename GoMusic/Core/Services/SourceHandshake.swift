import Foundation

/// Handshake against a candidate server without touching active SettingsRepository / 401 fanout.
enum SourceHandshake {
    enum Outcome: Equatable {
        case about(ServerAbout)
        case reachableWithoutAbout
    }

    static func ping(
        baseURL: URL,
        token: String,
        session: URLSession = AppURLSessions.api,
        decoder: JSONDecoder = .apiDecoder
    ) async throws -> Outcome {
        do {
            let data = try await authenticatedData(
                baseURL: baseURL,
                path: "/api/about",
                queryItems: [],
                token: token,
                session: session,
                decoder: decoder
            )
            let about = try decoder.decode(ServerAbout.self, from: data)
            return .about(about)
        } catch APIError.notFound {
            // Older servers without /api/about.
        } catch APIError.decodingFailed {
            // Unexpected body — try tracks fallback.
        }

        _ = try await authenticatedData(
            baseURL: baseURL,
            path: "/api/tracks",
            queryItems: [
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "limit", value: "1")
            ],
            token: token,
            session: session,
            decoder: decoder
        )
        return .reachableWithoutAbout
    }

    private static func authenticatedData(
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem],
        token: String,
        session: URLSession,
        decoder: JSONDecoder
    ) async throws -> Data {
        guard var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }

        try validate(response, data: data, decoder: decoder)
        return data
    }

    private static func validate(_ response: URLResponse, data: Data, decoder: JSONDecoder) throws {
        guard let http = response as? HTTPURLResponse else { return }
        let message = (try? decoder.decode(APIErrorResponse.self, from: data))?.message

        switch http.statusCode {
        case 200...299:
            return
        case 401:
            throw APIError.unauthorized(message)
        case 404:
            throw APIError.notFound
        default:
            throw APIError.serverError(statusCode: http.statusCode, message: message)
        }
    }
}

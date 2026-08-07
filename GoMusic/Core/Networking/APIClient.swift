import Foundation

/// Сборка URLRequest без MainActor — ImageLoader и кэш не блокируют UI.
struct APIRequestBuilder: @unchecked Sendable {
    private let settingsRepository: SettingsRepository

    init(settingsRepository: SettingsRepository) {
        self.settingsRepository = settingsRepository
    }

    func buildRequest(for endpoint: APIEndpoint) throws -> URLRequest {
        guard let baseURL = settingsRepository.serverURL else {
            throw APIError.noConnectionSettings
        }
        guard let token = settingsRepository.bearerToken, !token.isEmpty else {
            throw APIError.noConnectionSettings
        }

        guard var components = URLComponents(
            url: baseURL.appending(path: endpoint.path),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }

        let queryItems = endpoint.queryItems
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    func buildStreamRequest(for trackID: String) throws -> URLRequest {
        var request = try buildRequest(for: .trackStream(id: trackID))
        request.setValue("audio/*", forHTTPHeaderField: "Accept")
        return request
    }

    func buildCoverRequest(forAlbumID albumID: String, coverPath: String? = nil) throws -> URLRequest {
        var request: URLRequest
        if let coverPath, !coverPath.isEmpty {
            request = try buildRelativeMediaRequest(path: coverPath)
        } else {
            request = try buildRequest(for: .albumCover(albumID: albumID))
        }
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    /// Относительный путь с бэка, например `/api/albums/{id}/cover`.
    func buildRelativeMediaRequest(path: String) throws -> URLRequest {
        guard let baseURL = settingsRepository.serverURL else {
            throw APIError.noConnectionSettings
        }
        guard let token = settingsRepository.bearerToken, !token.isEmpty else {
            throw APIError.noConnectionSettings
        }

        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let relative = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        guard !relative.isEmpty else { throw APIError.invalidURL }

        let url = baseURL.appending(path: relative)
        var request = URLRequest(url: url)
        request.httpMethod = HTTPMethod.get.rawValue
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    func buildCoverRequest(forTrackID trackID: String) throws -> URLRequest {
        var request = try buildRequest(for: .trackCover(id: trackID))
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    /// Stream URL с `?token=` — AVPlayer сам шлёт Range; Bearer-header на Range часто ломается.
    func streamURL(forTrackID trackID: String) throws -> URL {
        try authenticatedMediaURL(path: "/api/tracks/\(trackID)/stream")
    }

    /// Custom-scheme URL для AVPlayer + ResourceLoader (без токена в query).
    func streamingAssetURL(forTrackID trackID: String) -> URL {
        AuthenticatedStreamResourceLoader.assetURL(forTrackID: trackID)
    }

    // MARK: - Private

    private func authenticatedMediaURL(path: String) throws -> URL {
        guard let baseURL = settingsRepository.serverURL else {
            throw APIError.noConnectionSettings
        }
        guard let token = settingsRepository.bearerToken, !token.isEmpty else {
            throw APIError.noConnectionSettings
        }

        guard var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }

        components.queryItems = [URLQueryItem(name: "token", value: token)]

        guard let url = components.url else {
            throw APIError.invalidURL
        }
        return url
    }
}

final class APIClient: Sendable {
    private let settingsRepository: SettingsRepository
    private let requestBuilder: APIRequestBuilder
    private let session: URLSession
    private let decoder: JSONDecoder

    init(
        settingsRepository: SettingsRepository,
        requestBuilder: APIRequestBuilder? = nil,
        session: URLSession = .shared,
        decoder: JSONDecoder = .apiDecoder
    ) {
        self.settingsRepository = settingsRepository
        self.requestBuilder = requestBuilder ?? APIRequestBuilder(settingsRepository: settingsRepository)
        self.session = session
        self.decoder = decoder
    }

    var streamRequestBuilder: APIRequestBuilder { requestBuilder }

    func request<T: Decodable>(_ endpoint: APIEndpoint, as type: T.Type = T.self) async throws -> T {
        let request = try requestBuilder.buildRequest(for: endpoint)
        let (data, response) = try await perform(request)
        return try decode(data, as: type)
    }

    func requestData(_ endpoint: APIEndpoint) async throws -> Data {
        let request = try requestBuilder.buildRequest(for: endpoint)
        let (data, _) = try await perform(request)
        return data
    }

    func requestArray<T: Decodable>(_ endpoint: APIEndpoint, as type: T.Type = T.self) async throws -> [T] {
        let request = try requestBuilder.buildRequest(for: endpoint)
        let (data, _) = try await perform(request)
        return try decodeArray(data, as: type)
    }

    func about() async throws -> ServerAbout {
        try await request(.about)
    }

    /// Prefers `/api/about`, falls back to a tiny tracks page for older servers.
    func pingServer() async throws -> ServerAbout? {
        do {
            return try await about()
        } catch APIError.notFound {
            try await testConnection()
            return nil
        } catch APIError.decodingFailed {
            try await testConnection()
            return nil
        }
    }

    /// Проверка подключения — запрашиваем одну страницу треков.
    func testConnection() async throws {
        let _: PaginatedResponse<Track> = try await request(
            .tracks(page: 1, limit: 1, sort: nil, filter: nil, search: nil, albumID: nil, artistID: nil)
        )
    }

    func rescanLibrary() async throws -> RescanResponse {
        let request = try requestBuilder.buildRequest(for: .rescan)
        let (data, response) = try await perform(request)
        try validate(response, data: data)
        return try decode(data, as: RescanResponse.self)
    }

    func makeRequest(for endpoint: APIEndpoint) throws -> URLRequest {
        try requestBuilder.buildRequest(for: endpoint)
    }

    func makeStreamRequest(for trackID: String) throws -> URLRequest {
        try requestBuilder.buildStreamRequest(for: trackID)
    }

    /// Для AVPlayer: `?token=` в query — Range-запросы без проблем с Authorization.
    func streamURL(forTrackID trackID: String) throws -> URL {
        try requestBuilder.streamURL(forTrackID: trackID)
    }

    func streamingAssetURL(forTrackID trackID: String) -> URL {
        requestBuilder.streamingAssetURL(forTrackID: trackID)
    }

    // MARK: - Private

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            try validate(response, data: data)
            return (data, response)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }
    }

    private func validate(_ response: URLResponse, data: Data) throws {
        guard let httpResponse = response as? HTTPURLResponse else { return }
        let message = parseErrorMessage(from: data)

        switch httpResponse.statusCode {
        case 200...299:
            return
        case 401:
            var userInfo: [AnyHashable: Any] = [:]
            if let sourceId = settingsRepository.activeSourceId {
                userInfo[AppNotification.UserInfoKey.sourceId] = sourceId.uuidString
            }
            NotificationCenter.default.post(
                name: AppNotification.sourceUnauthorized,
                object: nil,
                userInfo: userInfo
            )
            throw APIError.unauthorized(message)
        case 403:
            throw APIError.forbidden(message)
        case 404:
            throw APIError.notFound
        default:
            throw APIError.serverError(statusCode: httpResponse.statusCode, message: message)
        }
    }

    private func parseErrorMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let payload = try? decoder.decode(APIErrorResponse.self, from: data),
              let message = payload.message,
              !message.isEmpty else {
            return nil
        }
        return message
    }

    private func decode<T: Decodable>(_ data: Data, as type: T.Type) throws -> T {
        guard !data.isEmpty else {
            if T.self == EmptyAPIResponse.self {
                return EmptyAPIResponse() as! T
            }
            throw APIError.decodingFailed
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }

    private func decodeArray<T: Decodable>(_ data: Data, as type: T.Type) throws -> [T] {
        guard !data.isEmpty else { return [] }

        do {
            return try decoder.decode([T].self, from: data)
        } catch {
            throw APIError.decodingFailed
        }
    }
}

/// Placeholder для эндпоинтов без тела ответа.
struct EmptyAPIResponse: Decodable, Sendable {
    init() {}
}

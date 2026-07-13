import AVFoundation
import Foundation

/// Проксирует AVPlayer-запросы на реальный stream URL с `Authorization`, без `?token=` в query.
/// Опционально tees contiguous байты в disk cache (один download вместо stream + background).
final class AuthenticatedStreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let urlScheme = "gomusic-stream"

    private let requestBuilder: APIRequestBuilder
    private let session: URLSession
    private let queue = DispatchQueue(label: "com.gomusic.stream-resource-loader")
    private var loadingTasks: [ObjectIdentifier: URLSessionTask] = [:]
    private let teeWriter: StreamTeeWriter?

    init(
        requestBuilder: APIRequestBuilder,
        session: URLSession = .shared,
        teeWriter: StreamTeeWriter? = nil
    ) {
        self.requestBuilder = requestBuilder
        self.session = session
        self.teeWriter = teeWriter
        super.init()
    }

    static func assetURL(forTrackID trackID: String) -> URL {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "track"
        components.path = "/\(trackID)"
        return components.url ?? URL(string: "\(urlScheme)://track/\(trackID)")!
    }

    static func trackID(from assetURL: URL) -> String? {
        guard assetURL.scheme == urlScheme else { return nil }
        let path = assetURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? nil : path
    }

    func cancelAll() {
        queue.async {
            for task in self.loadingTasks.values {
                task.cancel()
            }
            self.loadingTasks.removeAll()
            self.teeWriter?.cancel()
        }
    }

    // MARK: - AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let trackID = Self.trackID(from: loadingRequest.request.url ?? URL(fileURLWithPath: "/")) else {
            loadingRequest.finishLoading(with: URLError(.badURL))
            return false
        }

        let request: URLRequest
        do {
            request = try makeUpstreamRequest(trackID: trackID, loadingRequest: loadingRequest)
        } catch {
            loadingRequest.finishLoading(with: error)
            return false
        }

        let requestOffset = loadingRequest.dataRequest?.requestedOffset ?? 0
        let requestID = ObjectIdentifier(loadingRequest)
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            self?.queue.async {
                self?.loadingTasks[requestID] = nil
                self?.fulfill(
                    loadingRequest: loadingRequest,
                    requestOffset: requestOffset,
                    data: data,
                    response: response,
                    error: error
                )
            }
        }

        queue.async {
            self.loadingTasks[requestID] = task
        }
        task.resume()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let requestID = ObjectIdentifier(loadingRequest)
        queue.async {
            self.loadingTasks[requestID]?.cancel()
            self.loadingTasks[requestID] = nil
        }
    }

    // MARK: - Private

    private func makeUpstreamRequest(
        trackID: String,
        loadingRequest: AVAssetResourceLoadingRequest
    ) throws -> URLRequest {
        var request = try requestBuilder.buildStreamRequest(for: trackID)

        if let dataRequest = loadingRequest.dataRequest {
            let lower = dataRequest.requestedOffset
            let length = dataRequest.requestedLength
            if dataRequest.requestsAllDataToEndOfResource {
                request.setValue("bytes=\(lower)-", forHTTPHeaderField: "Range")
            } else if length > 0 {
                let upper = lower + Int64(length) - 1
                request.setValue("bytes=\(lower)-\(upper)", forHTTPHeaderField: "Range")
            }
        }

        return request
    }

    private func fulfill(
        loadingRequest: AVAssetResourceLoadingRequest,
        requestOffset: Int64,
        data: Data?,
        response: URLResponse?,
        error: Error?
    ) {
        if let error {
            if (error as? URLError)?.code == .cancelled {
                return
            }
            loadingRequest.finishLoading(with: error)
            return
        }

        guard let http = response as? HTTPURLResponse else {
            loadingRequest.finishLoading(with: URLError(.badServerResponse))
            return
        }

        guard (200...299).contains(http.statusCode) else {
            loadingRequest.finishLoading(with: URLError(.badServerResponse))
            return
        }

        if let length = contentLength(from: http) {
            teeWriter?.setContentLength(length)
        }

        if let info = loadingRequest.contentInformationRequest {
            info.contentType = http.mimeType ?? "audio/flac"
            info.isByteRangeAccessSupported = true
            if let length = contentLength(from: http) {
                info.contentLength = length
            }
        }

        if let dataRequest = loadingRequest.dataRequest, let data, !data.isEmpty {
            let writeOffset = responseStartOffset(from: http) ?? requestOffset
            teeWriter?.write(data, at: writeOffset)
            dataRequest.respond(with: data)
        }

        loadingRequest.finishLoading()
    }

    private func contentLength(from response: HTTPURLResponse) -> Int64? {
        if let range = response.value(forHTTPHeaderField: "Content-Range"),
           let total = range.split(separator: "/").last,
           let length = Int64(total) {
            return length
        }
        if response.expectedContentLength > 0 {
            return response.expectedContentLength
        }
        return nil
    }

    private func responseStartOffset(from response: HTTPURLResponse) -> Int64? {
        guard let range = response.value(forHTTPHeaderField: "Content-Range") else {
            return response.statusCode == 200 ? 0 : nil
        }
        // bytes 0-1023/5000
        let trimmed = range.replacingOccurrences(of: "bytes ", with: "")
        guard let start = trimmed.split(separator: "-").first, let offset = Int64(start) else {
            return nil
        }
        return offset
    }
}

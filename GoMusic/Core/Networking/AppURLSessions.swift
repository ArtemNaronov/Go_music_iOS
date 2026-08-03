import Foundation

/// Dedicated sessions so image/audio/API don't share URLCache.shared and double-hold bodies in RAM.
enum AppURLSessions {
    static let api: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(
            memoryCapacity: 2 * 1024 * 1024,
            diskCapacity: 8 * 1024 * 1024
        )
        config.requestCachePolicy = .useProtocolCachePolicy
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    /// ImageLoader has its own memory + disk cache — disable URLCache here.
    static let images: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    /// Stream / download — never keep audio bodies in URLCache.
    static let audio: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 60 * 30
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config)
    }()
}

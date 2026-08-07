import Foundation

enum APIError: LocalizedError, Equatable {
    case invalidURL
    case unauthorized(String?)
    case forbidden(String?)
    case notFound
    case serverError(statusCode: Int, message: String?)
    case decodingFailed
    case networkError(String)
    case noConnectionSettings

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Invalid server URL."
        case .unauthorized(let message):
            message ?? "Invalid or expired token. Scan a new QR code."
        case .forbidden(let message):
            message ?? "This action is not allowed for this connection."
        case .notFound:
            "Resource not found."
        case .serverError(let statusCode, let message):
            message ?? "Server error (HTTP \(statusCode))."
        case .decodingFailed:
            "Failed to parse server response."
        case .networkError(let message):
            message
        case .noConnectionSettings:
            "Server URL and token are not configured."
        }
    }
}

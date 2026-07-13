import Foundation

struct ConnectionSettings: Equatable, Sendable {
    let serverURL: URL
    let bearerToken: String
}

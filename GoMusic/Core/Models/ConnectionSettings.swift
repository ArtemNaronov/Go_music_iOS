import Foundation

struct ConnectionSettings: Equatable, Sendable {
    let serverURL: URL
    let bearerToken: String
    let displayName: String?
    let inviteID: String?

    init(
        serverURL: URL,
        bearerToken: String,
        displayName: String? = nil,
        inviteID: String? = nil
    ) {
        self.serverURL = serverURL
        self.bearerToken = bearerToken
        self.displayName = displayName
        self.inviteID = inviteID
    }
}

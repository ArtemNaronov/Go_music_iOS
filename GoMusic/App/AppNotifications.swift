import Foundation

enum AppNotification {
    static let unauthorized = Notification.Name("com.gomusic.unauthorized")
    /// Active source got HTTP 401 — mark that profile, do not wipe others.
    static let sourceUnauthorized = Notification.Name("com.gomusic.sourceUnauthorized")
    static let activeSourceDidChange = Notification.Name("com.gomusic.activeSourceDidChange")
    static let likedTracksDidChange = Notification.Name("com.gomusic.likedTracksDidChange")

    enum UserInfoKey {
        static let sourceId = "sourceId"
    }
}

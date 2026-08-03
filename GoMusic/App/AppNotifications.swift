import Foundation

enum AppNotification {
    static let unauthorized = Notification.Name("com.gomusic.unauthorized")
    static let likedTracksDidChange = Notification.Name("com.gomusic.likedTracksDidChange")
}

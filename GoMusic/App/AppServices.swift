import Foundation

/// Shared composition root for phone UI and CarPlay.
@MainActor
enum AppServices {
    static let shared = AppDependencies()
}

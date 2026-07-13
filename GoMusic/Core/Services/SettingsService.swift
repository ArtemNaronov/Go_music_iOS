import Foundation

struct SettingsService {
    private enum Keys {
        static let serverURL = "com.gomusic.settings.serverURL"
        static let isConfigured = "com.gomusic.settings.isConfigured"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var serverURLString: String? {
        get { defaults.string(forKey: Keys.serverURL) }
        set { defaults.set(newValue, forKey: Keys.serverURL) }
    }

    var isConfigured: Bool {
        get { defaults.bool(forKey: Keys.isConfigured) }
        set { defaults.set(newValue, forKey: Keys.isConfigured) }
    }

    func clear() {
        defaults.removeObject(forKey: Keys.serverURL)
        defaults.removeObject(forKey: Keys.isConfigured)
    }
}

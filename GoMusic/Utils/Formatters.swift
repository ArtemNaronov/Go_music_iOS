import Foundation

enum DurationNormalizer {
    /// Бэкенд отдаёт duration в секундах. Старые записи могли быть ~1000× больше.
    static func seconds(from raw: TimeInterval?) -> TimeInterval {
        guard let raw, raw.isFinite, raw > 0 else { return 0 }
        if raw > 10_000 { return raw / 1_000 }
        return raw
    }
}

enum DurationFormatter {
    static func string(from duration: TimeInterval?) -> String {
        let normalized = DurationNormalizer.seconds(from: duration)
        guard normalized > 0 else { return "--:--" }

        let total = Int(normalized.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

enum ByteCountFormatterHelper {
    static func string(from bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

extension Bundle {
    static var appVersion: String {
        let version = main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

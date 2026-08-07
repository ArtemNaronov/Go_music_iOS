import Foundation

/// Кэш аудио — actor для безопасных параллельных загрузок и LRU eviction.
actor StreamCacheService {
    private enum Keys {
        static let pinnedIDs = "com.gomusic.cache.pinnedTrackIDs"
        static func pinnedIDs(for sourceKey: String) -> String {
            "com.gomusic.cache.\(sourceKey).pinnedTrackIDs"
        }
    }

    private let session: URLSession
    private let rootCacheDirectory: URL
    private var cacheDirectory: URL
    private var inflight: [String: Task<URL, Error>] = [:]
    private let maxCacheBytes: Int64
    private var pinnedIDs: Set<String>
    private var sourceKey = "legacy"

    init(session: URLSession = .shared, maxCacheBytes: Int64 = 2 * 1024 * 1024 * 1024) {
        self.session = session
        self.maxCacheBytes = maxCacheBytes
        self.pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.pinnedIDs) ?? [])

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        rootCacheDirectory = base.appending(path: "AudioCache", directoryHint: .isDirectory)
        cacheDirectory = rootCacheDirectory
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func setSourceId(_ sourceId: UUID?) {
        let newKey = sourceId?.uuidString ?? "legacy"
        guard newKey != sourceKey else { return }
        sourceKey = newKey
        if let sourceId {
            cacheDirectory = rootCacheDirectory.appending(path: sourceId.uuidString, directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            migrateLegacyFilesIfNeeded(into: cacheDirectory)
            pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.pinnedIDs(for: newKey)) ?? [])
            // One-shot: adopt legacy global pins when namespaced set is empty.
            if pinnedIDs.isEmpty,
               let legacy = UserDefaults.standard.stringArray(forKey: Keys.pinnedIDs),
               !legacy.isEmpty {
                pinnedIDs = Set(legacy)
                persistPinnedIDs()
                UserDefaults.standard.removeObject(forKey: Keys.pinnedIDs)
            }
        } else {
            cacheDirectory = rootCacheDirectory
            pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.pinnedIDs) ?? [])
        }
    }

    func removeAllData(for sourceId: UUID) {
        let dir = rootCacheDirectory.appending(path: sourceId.uuidString, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: dir)
        UserDefaults.standard.removeObject(forKey: Keys.pinnedIDs(for: sourceId.uuidString))
        if sourceKey == sourceId.uuidString {
            pinnedIDs = []
            inflight.values.forEach { $0.cancel() }
            inflight.removeAll()
        }
    }

    func cachedURL(for track: Track) -> URL? {
        findCachedURL(for: track)
    }

    /// Destination paths for ResourceLoader tee (partial → final).
    func teeURLs(for track: Track) -> (partial: URL, final: URL) {
        let final = localURL(for: track)
        let partial = final.appendingPathExtension("partial")
        return (partial, final)
    }

    func noteCachedFile(at url: URL) {
        touch(url)
        try? evictIfNeeded(keeping: url)
    }

    func playbackURL(for track: Track, request: URLRequest) async throws -> URL {
        PlayerDebugLog.log("StreamCache.playbackURL track=\(track.id.prefix(8))…", category: "Cache")
        if let cached = findCachedURL(for: track) {
            touch(cached)
            PlayerDebugLog.log("cache HIT \(cached.lastPathComponent)", category: "Cache")
            return cached
        }

        let task: Task<URL, Error>
        if let existing = inflight[track.id] {
            task = existing
        } else {
            task = Task {
                try await self.downloadAndStore(track: track, request: request)
            }
            inflight[track.id] = task
            // Снимаем inflight только когда download реально завершился —
            // отмена ожидающего caller не должна ронять общий download.
            Task {
                _ = await task.result
                self.inflight[track.id] = nil
            }
        }

        return try await task.value
    }

    func isCached(trackID: String, format: String?) -> Bool {
        findCachedURL(trackID: trackID, format: format) != nil
    }

    func pin(trackID: String) {
        pinnedIDs.insert(trackID)
        persistPinnedIDs()
    }

    func pin(trackIDs: Set<String>) {
        pinnedIDs.formUnion(trackIDs)
        persistPinnedIDs()
    }

    func unpin(trackID: String) {
        pinnedIDs.remove(trackID)
        persistPinnedIDs()
    }

    func removeCached(for track: Track) {
        cancelInflight(for: track.id)
        removeCachedFiles(trackID: track.id)
    }

    func cacheSizeInBytes() -> Int64 {
        directorySize()
    }

    /// Clears opportunistic cache. Pinned liked downloads are kept by default.
    func clearCache(keepingPinned: Bool = true) {
        for task in inflight.values {
            task.cancel()
        }
        inflight.removeAll()

        guard keepingPinned, !pinnedIDs.isEmpty else {
            try? FileManager.default.removeItem(at: cacheDirectory)
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            return
        }

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        for url in files {
            if isPinnedFile(url) { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Private

    private func downloadAndStore(track: Track, request: URLRequest) async throws -> URL {
        if let cached = findCachedURL(for: track) {
            touch(cached)
            return cached
        }

        PlayerDebugLog.log("cache MISS, downloading…", category: "Cache")
        let destination = localURL(for: track)
        try? FileManager.default.removeItem(at: destination)
        try await download(request: request, to: destination)

        guard !Task.isCancelled else {
            try? FileManager.default.removeItem(at: destination)
            throw CancellationError()
        }

        guard isValidCachedFile(at: destination) else {
            PlayerDebugLog.error("invalid cached file", category: "Cache")
            try? FileManager.default.removeItem(at: destination)
            throw URLError(.cannotDecodeContentData)
        }

        touch(destination)
        try? evictIfNeeded(keeping: destination)
        PlayerDebugLog.log("download done \(destination.lastPathComponent)", category: "Cache")
        return destination
    }

    private func findCachedURL(for track: Track) -> URL? {
        findCachedURL(trackID: track.id, format: track.format)
    }

    private func findCachedURL(trackID: String, format: String?) -> URL? {
        let preferred = localURL(trackID: trackID, format: format)
        if isValidCachedFile(at: preferred) {
            return preferred
        }

        let safeID = trackID.replacingOccurrences(of: "/", with: "_")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return nil
        }

        return files.first { url in
            url.lastPathComponent.hasPrefix("\(safeID).") && isValidCachedFile(at: url)
        }
    }

    private func localURL(for track: Track) -> URL {
        localURL(trackID: track.id, format: track.format)
    }

    private func localURL(trackID: String, format: String?) -> URL {
        let ext = sanitizedExtension(format)
        let safeID = trackID.replacingOccurrences(of: "/", with: "_")
        return cacheDirectory.appending(path: "\(safeID).\(ext)")
    }

    private func sanitizedExtension(_ format: String?) -> String {
        guard let format, !format.isEmpty else { return "audio" }

        let lower = format.lowercased()
        if lower.contains("flac") { return "flac" }
        if lower.contains("mp3") || lower.contains("mpeg") { return "mp3" }
        if lower.contains("m4a") || lower.contains("mp4") { return "m4a" }
        if lower.contains("wav") { return "wav" }
        if lower.contains("aac") { return "aac" }
        if lower.contains("ogg") { return "ogg" }

        let component = lower.split(separator: "/").last.map(String.init) ?? lower
        let cleaned = component
            .replacingOccurrences(of: ".", with: "")
            .filter { $0.isLetter || $0.isNumber }

        return cleaned.isEmpty ? "audio" : String(cleaned.prefix(8))
    }

    private func isValidCachedFile(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0 else {
            return false
        }
        return true
    }

    private func download(request: URLRequest, to destination: URL) async throws {
        let (tempURL, response) = try await session.download(for: request)

        guard !Task.isCancelled else {
            try? FileManager.default.removeItem(at: tempURL)
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            try? FileManager.default.removeItem(at: tempURL)
            throw URLError(.badServerResponse)
        }

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }

        try FileManager.default.moveItem(at: tempURL, to: destination)
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: url.path
        )
    }

    private func directorySize() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return 0
        }

        return files.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    private func evictIfNeeded(keeping keepURL: URL) throws {
        var total = directorySize()
        guard total > maxCacheBytes else { return }

        let files = try FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        )

        let sorted = files.sorted { lhs, rhs in
            let leftDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rightDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return leftDate < rightDate
        }

        for url in sorted {
            if url == keepURL { continue }
            if isPinnedFile(url) { continue }
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? FileManager.default.removeItem(at: url)
            total -= size
            PlayerDebugLog.log("evicted \(url.lastPathComponent)", category: "Cache")
            if total <= maxCacheBytes {
                break
            }
        }
    }

    private func cancelInflight(for trackID: String) {
        inflight[trackID]?.cancel()
        inflight[trackID] = nil
    }

    private func removeCachedFiles(trackID: String) {
        let safeID = trackID.replacingOccurrences(of: "/", with: "_")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        for url in files where url.lastPathComponent.hasPrefix("\(safeID).") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func isPinnedFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return pinnedIDs.contains { id in
            let safeID = id.replacingOccurrences(of: "/", with: "_")
            return name.hasPrefix("\(safeID).")
        }
    }

    private func persistPinnedIDs() {
        if sourceKey == "legacy" {
            UserDefaults.standard.set(Array(pinnedIDs), forKey: Keys.pinnedIDs)
        } else {
            UserDefaults.standard.set(Array(pinnedIDs), forKey: Keys.pinnedIDs(for: sourceKey))
        }
    }

    private func migrateLegacyFilesIfNeeded(into directory: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: rootCacheDirectory,
            includingPropertiesForKeys: [.isDirectoryKey]
        ) else {
            return
        }

        for url in files {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory { continue }
            let destination = directory.appending(path: url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: url)
            } else {
                try? FileManager.default.moveItem(at: url, to: destination)
            }
        }
    }
}

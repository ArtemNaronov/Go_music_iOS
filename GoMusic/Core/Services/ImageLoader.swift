import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Загрузка и декодирование изображений вне MainActor.
actor ImageLoader {
    private let requestBuilder: APIRequestBuilder
    private let session: URLSession
    private let cacheNamespaceProvider: @Sendable () -> String
    /// Cost-limited; purged under memory pressure (unlike a Dictionary of UIImages).
    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 80
        return cache
    }()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private let diskCacheDirectory: URL
    private let maxDiskBytes: Int64 = 200 * 1024 * 1024

    init(
        requestBuilder: APIRequestBuilder,
        session: URLSession = AppURLSessions.images,
        cacheNamespaceProvider: @escaping @Sendable () -> String = { "legacy" }
    ) {
        self.requestBuilder = requestBuilder
        self.session = session
        self.cacheNamespaceProvider = cacheNamespaceProvider

        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskCacheDirectory = base.appending(path: "ImageCache", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
    }

    func image(forAlbumID albumID: String, coverPath: String? = nil, maxPixelSize: CGFloat = 512) async -> UIImage? {
        let pixelSize = Self.normalizedPixelSize(maxPixelSize)
        let cacheKey = "\(cacheNamespaceProvider())-album-cover-\(albumID)-\(coverPath ?? "")-\(Int(pixelSize))"
        return await loadImage(cacheKey: cacheKey, maxPixelSize: pixelSize) {
            try requestBuilder.buildCoverRequest(forAlbumID: albumID, coverPath: coverPath)
        }
    }

    func image(forTrackID trackID: String, maxPixelSize: CGFloat = 512) async -> UIImage? {
        let pixelSize = Self.normalizedPixelSize(maxPixelSize)
        let cacheKey = "\(cacheNamespaceProvider())-track-cover-\(trackID)-\(Int(pixelSize))"
        return await loadImage(cacheKey: cacheKey, maxPixelSize: pixelSize) {
            try requestBuilder.buildCoverRequest(forTrackID: trackID)
        }
    }

    func cacheSizeInBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskCacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return 0
        }

        return files.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    func clearCache() {
        for task in inflight.values {
            task.cancel()
        }
        inflight.removeAll()
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskCacheDirectory)
        try? FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Private

    /// Collapse near-duplicate sizes so the same cover isn't stored 4–6 times in RAM.
    private nonisolated static func normalizedPixelSize(_ size: CGFloat) -> CGFloat {
        switch size {
        case ...160: return 128
        case ...320: return 256
        default: return 512
        }
    }

    private func loadImage(
        cacheKey: String,
        maxPixelSize: CGFloat,
        requestProvider: () throws -> URLRequest
    ) async -> UIImage? {
        if let cached = await cachedImage(forKey: cacheKey, maxPixelSize: maxPixelSize) {
            return cached
        }

        let task: Task<UIImage?, Never>
        if let existing = inflight[cacheKey] {
            task = existing
        } else {
            let request: URLRequest
            do {
                request = try requestProvider()
            } catch {
                return nil
            }

            task = Task<UIImage?, Never> {
                await self.fetchAndStore(cacheKey: cacheKey, maxPixelSize: maxPixelSize, request: request)
            }
            inflight[cacheKey] = task
            Task {
                _ = await task.value
                self.inflight[cacheKey] = nil
            }
        }

        return await task.value
    }

    private func fetchAndStore(
        cacheKey: String,
        maxPixelSize: CGFloat,
        request: URLRequest
    ) async -> UIImage? {
        if let cached = await cachedImage(forKey: cacheKey, maxPixelSize: maxPixelSize) {
            return cached
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled else { return nil }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }

            let pixelSize = maxPixelSize
            let image = await Task.detached(priority: .utility) {
                Self.downsampledImage(from: data, maxPixelSize: pixelSize)
            }.value

            guard let image else { return nil }
            await store(image, forKey: cacheKey)
            return image
        } catch {
            return nil
        }
    }

    private func cachedImage(forKey key: String, maxPixelSize: CGFloat) async -> UIImage? {
        let nsKey = key as NSString
        if let memory = memoryCache.object(forKey: nsKey) {
            return memory
        }

        let fileURL = diskURL(forKey: key)
        let pixelSize = maxPixelSize
        let image = await Task.detached(priority: .utility) {
            Self.downsampledImage(fromFile: fileURL, maxPixelSize: pixelSize)
        }.value

        guard let image else { return nil }
        touchDiskFile(fileURL)
        insertMemory(image, forKey: key)
        return image
    }

    private func store(_ image: UIImage, forKey key: String) async {
        insertMemory(image, forKey: key)
        let fileURL = diskURL(forKey: key)
        let maxBytes = maxDiskBytes
        let directory = diskCacheDirectory
        await Task.detached(priority: .utility) {
            guard let data = image.jpegData(compressionQuality: 0.85) else { return }
            try? data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()],
                ofItemAtPath: fileURL.path
            )
            Self.evictDiskIfNeeded(in: directory, maxBytes: maxBytes, keeping: fileURL)
        }.value
    }

    private func touchDiskFile(_ url: URL) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: url.path
        )
    }

    private nonisolated static func evictDiskIfNeeded(
        in directory: URL,
        maxBytes: Int64,
        keeping keepURL: URL
    ) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else {
            return
        }

        var total = files.reduce(Int64(0)) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
        guard total > maxBytes else { return }

        let sorted = files.sorted { lhs, rhs in
            let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left < right
        }

        for url in sorted {
            if url == keepURL { continue }
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? FileManager.default.removeItem(at: url)
            total -= size
            if total <= maxBytes { break }
        }
    }

    private func insertMemory(_ image: UIImage, forKey key: String) {
        let cost = Self.memoryCost(for: image)
        memoryCache.setObject(image, forKey: key as NSString, cost: cost)
    }

    private nonisolated static func memoryCost(for image: UIImage) -> Int {
        let width = Int(image.size.width * image.scale)
        let height = Int(image.size.height * image.scale)
        return max(width * height * 4, 1)
    }

    private func diskURL(forKey key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8))
        let filename = hash.compactMap { String(format: "%02x", $0) }.joined()
        return diskCacheDirectory.appending(path: filename)
    }

    private nonisolated static func downsampledImage(from data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data)
        }
        return thumbnail(from: source, maxPixelSize: maxPixelSize) ?? UIImage(data: data)
    }

    private nonisolated static func downsampledImage(fromFile url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private nonisolated static func thumbnail(from source: CGImageSource, maxPixelSize: CGFloat) -> UIImage? {
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

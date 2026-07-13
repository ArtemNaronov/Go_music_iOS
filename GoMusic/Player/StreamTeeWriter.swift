import Foundation

/// Пишет contiguous байты с offset 0 в partial-файл; при полном файле — finalize в кэш.
final class StreamTeeWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.gomusic.stream-tee")
    private let partialURL: URL
    private let finalURL: URL
    private var handle: FileHandle?
    private var contentLength: Int64?
    private var nextOffset: Int64 = 0
    private var isFinalized = false
    private var isAbandoned = false

    var onComplete: (@Sendable (URL) -> Void)?

    init(partialURL: URL, finalURL: URL) {
        self.partialURL = partialURL
        self.finalURL = finalURL
        try? FileManager.default.removeItem(at: partialURL)
        FileManager.default.createFile(atPath: partialURL.path, contents: nil)
        handle = try? FileHandle(forWritingTo: partialURL)
    }

    func setContentLength(_ length: Int64) {
        queue.async {
            guard length > 0 else { return }
            self.contentLength = length
            self.tryFinalizeLocked()
        }
    }

    /// Пишет только contiguous данные с начала файла. Пропуски → abandon tee.
    func write(_ data: Data, at offset: Int64) {
        queue.async {
            guard !self.isFinalized, !self.isAbandoned, let handle = self.handle else { return }
            guard !data.isEmpty else { return }

            if offset > self.nextOffset {
                // AVPlayer прыгнул вперёд — не собираем дырявый файл.
                self.abandonLocked()
                return
            }
            if offset + Int64(data.count) <= self.nextOffset {
                return
            }

            let skip = Int(self.nextOffset - offset)
            let slice = skip > 0 ? data.subdata(in: skip..<data.count) : data
            guard !slice.isEmpty else { return }

            do {
                try handle.seek(toOffset: UInt64(self.nextOffset))
                try handle.write(contentsOf: slice)
                self.nextOffset += Int64(slice.count)
                self.tryFinalizeLocked()
            } catch {
                PlayerDebugLog.warn("tee write failed: \(error.localizedDescription)", category: "Cache")
                self.abandonLocked()
            }
        }
    }

    func cancel() {
        queue.async {
            self.abandonLocked()
        }
    }

    // MARK: - Private

    private func tryFinalizeLocked() {
        guard !isFinalized, !isAbandoned else { return }
        guard let contentLength, contentLength > 0, nextOffset >= contentLength else { return }
        guard let handle else { return }

        do {
            try handle.close()
            self.handle = nil

            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: partialURL, to: finalURL)
            isFinalized = true
            PlayerDebugLog.log("tee complete \(finalURL.lastPathComponent)", category: "Cache")
            onComplete?(finalURL)
        } catch {
            PlayerDebugLog.warn("tee finalize failed: \(error.localizedDescription)", category: "Cache")
            abandonLocked()
        }
    }

    private func abandonLocked() {
        guard !isAbandoned else { return }
        isAbandoned = true
        try? handle?.close()
        handle = nil
        try? FileManager.default.removeItem(at: partialURL)
    }
}

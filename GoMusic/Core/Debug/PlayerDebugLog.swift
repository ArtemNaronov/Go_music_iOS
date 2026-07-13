import Foundation
import os

/// Журнал отладки плеера — виден в Xcode Console и в Settings → Debug Log.
enum PlayerDebugLog {
    private static let logger = Logger(subsystem: "com.gomusic.app", category: "Player")
    private static let store = LogStore()

    static func log(
        _ message: String,
        category: String = "Player",
        file: StaticString = #fileID,
        line: UInt = #line,
        function: StaticString = #function
    ) {
        let thread = ThreadContext.current
        let lineText = "[\(category)] \(message) | \(thread.summary) | \(file):\(line) \(function)"
        logger.info("\(lineText, privacy: .public)")
        Task { await store.append(lineText) }
    }

    static func warn(
        _ message: String,
        category: String = "Player",
        file: StaticString = #fileID,
        line: UInt = #line,
        function: StaticString = #function
    ) {
        let thread = ThreadContext.current
        let lineText = "⚠️ [\(category)] \(message) | \(thread.summary) | \(file):\(line) \(function)"
        logger.warning("\(lineText, privacy: .public)")
        Task { await store.append(lineText) }
    }

    static func error(
        _ message: String,
        category: String = "Player",
        file: StaticString = #fileID,
        line: UInt = #line,
        function: StaticString = #function
    ) {
        let thread = ThreadContext.current
        let lineText = "❌ [\(category)] \(message) | \(thread.summary) | \(file):\(line) \(function)"
        logger.error("\(lineText, privacy: .public)")
        Task { await store.append(lineText) }
    }

    /// Логирует контекст и, если не main queue, пишет явную ошибку (без падения).
    static func checkMainQueue(
        _ context: String,
        category: String = "Player",
        file: StaticString = #fileID,
        line: UInt = #line,
        function: StaticString = #function
    ) {
        let thread = ThreadContext.current
        if thread.isMain {
            log("✓ main queue OK: \(context)", category: category, file: file, line: line, function: function)
        } else {
            error("NOT on main queue: \(context)", category: category, file: file, line: line, function: function)
        }
    }

    static func recentLines() async -> [String] {
        await store.lines()
    }

    static func clear() async {
        await store.clear()
    }
}

private struct ThreadContext {
    let isMain: Bool
    let queueLabel: String
    let threadName: String

    static var current: ThreadContext {
        let rawLabel = __dispatch_queue_get_label(nil)
        let label = String(cString: rawLabel)
        return ThreadContext(
            isMain: Thread.isMainThread,
            queueLabel: label.isEmpty ? "(no label)" : label,
            threadName: Thread.current.name ?? "(unnamed)"
        )
    }

    var summary: String {
        "main=\(isMain) queue=\(queueLabel) thread=\(threadName)"
    }
}

private actor LogStore {
    private var buffer: [String] = []
    private let limit = 300

    func append(_ line: String) {
        buffer.append(line)
        if buffer.count > limit {
            buffer.removeFirst(buffer.count - limit)
        }
    }

    func lines() -> [String] {
        buffer
    }

    func clear() {
        buffer.removeAll()
    }
}

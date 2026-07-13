import Foundation
import OSLog

final class AppLogger {
    enum Level {
        case info
        case error
    }

    private let fileURL: URL
    private let queue = DispatchQueue(label: "com.foster1202.LatticeScribe.file-logger")
    private let systemLogger = Logger(subsystem: "com.foster1202.LatticeScribe", category: "desktop")
    private let timestampFormatter: ISO8601DateFormatter

    init(fileURL: URL) {
        self.fileURL = fileURL
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        timestampFormatter = formatter
    }

    func write(_ message: String, level: Level = .info) {
        let normalized = message.replacingOccurrences(of: "\u{0000}", with: "")
        switch level {
        case .info:
            systemLogger.info("\(normalized, privacy: .public)")
        case .error:
            systemLogger.error("\(normalized, privacy: .public)")
        }

        let timestamp = timestampFormatter.string(from: Date())
        let label = level == .error ? "ERROR" : "INFO"
        let line = "\(timestamp) [\(label)] \(normalized)\n"
        let target = fileURL

        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if !FileManager.default.fileExists(atPath: target.path) {
                FileManager.default.createFile(atPath: target.path, contents: nil)
            }
            do {
                let handle = try FileHandle(forWritingTo: target)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                // Unified logging remains available if the file cannot be written.
            }
        }
    }

    /// Waits for already-enqueued file writes. Call during orderly termination
    /// so the final backend diagnostics are not lost when the app exits.
    func flush() {
        queue.sync {}
    }
}

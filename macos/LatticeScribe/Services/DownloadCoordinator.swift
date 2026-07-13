import AppKit
import Foundation
import UniformTypeIdentifiers

struct LoopbackOrigin: Equatable {
    let scheme: String
    let host: String
    let port: Int

    init?(baseURL: URL) {
        guard let components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "http",
              components.host == "127.0.0.1",
              let port = components.port,
              (1...65_535).contains(port),
              components.user == nil,
              components.password == nil else {
            return nil
        }
        scheme = "http"
        host = "127.0.0.1"
        self.port = port
    }

    func contains(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.scheme?.lowercased() == scheme
            && components.host == host
            && components.port == port
            && components.user == nil
            && components.password == nil
    }

    func isSubtitleDownload(_ url: URL) -> Bool {
        guard contains(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.path.hasPrefix("/api/download/") else {
            return false
        }
        let format = components.queryItems?
            .first(where: { $0.name == "format" })?
            .value?
            .lowercased()
        return format == "srt" || format == "vtt"
    }
}

/// Allows redirects only when they remain on the exact ephemeral loopback
/// origin that launched the request. In particular, a redirect to localhost,
/// IPv6 loopback, HTTPS, or a different port is rejected before it is fetched.
final class ExactLoopbackRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let origin: LoopbackOrigin

    init(origin: LoopbackOrigin) {
        self.origin = origin
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let destination = request.url, origin.contains(destination) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

struct SubtitleDownloadRequest: Equatable {
    let url: URL
    let format: String
    let suggestedFilename: String

    init?(url: URL, originalFilename: String?, origin: LoopbackOrigin) {
        guard origin.isSubtitleDownload(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let format = components.queryItems?
                .first(where: { $0.name == "format" })?
                .value?
                .lowercased(),
              format == "srt" || format == "vtt" else {
            return nil
        }

        self.url = url
        self.format = format
        let originalStem = originalFilename.map {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent
        }
        let taskStem = url.deletingPathExtension().lastPathComponent
        let stem = SubtitleDownloadRequest.sanitizedStem(originalStem ?? taskStem)
        suggestedFilename = "\(stem.isEmpty ? "LatticeScribe-Subtitles" : stem).\(format)"
    }

    private static func sanitizedStem(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\")
            .union(.controlCharacters)
            .union(.newlines)
        let scalars = value.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }
        let normalized = scalars.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return String(normalized.prefix(120))
    }
}

@MainActor
final class DownloadCoordinator {
    private let origin: LoopbackOrigin
    private var isSaving = false

    init(origin: LoopbackOrigin) {
        self.origin = origin
    }

    func handleBridgeMessage(_ body: Any) {
        guard let dictionary = body as? [String: Any],
              let urlString = dictionary["url"] as? String,
              let url = URL(string: urlString),
              let request = SubtitleDownloadRequest(
                url: url,
                originalFilename: dictionary["originalFilename"] as? String,
                origin: origin
              ) else {
            showAlert(
                title: "Download blocked",
                message: "LatticeScribe rejected an invalid or non-local subtitle download request."
            )
            return
        }
        save(request)
    }

    func handleNavigationDownload(_ url: URL) {
        guard let request = SubtitleDownloadRequest(url: url, originalFilename: nil, origin: origin) else {
            return
        }
        save(request)
    }

    private func save(_ request: SubtitleDownloadRequest) {
        guard !isSaving else {
            NSSound.beep()
            return
        }
        isSaving = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isSaving = false }
            do {
                let data = try await self.fetch(request)
                guard let selectedURL = await self.chooseDestination(for: request) else { return }
                let destination = self.enforcingExtension(request.format, on: selectedURL)
                try data.write(to: destination, options: .atomic)
                self.showAlert(
                    title: "Subtitle saved",
                    message: "Saved \(destination.lastPathComponent) to \(destination.deletingLastPathComponent().path)."
                )
            } catch {
                self.showAlert(
                    title: "Could not save subtitle",
                    message: error.localizedDescription
                )
            }
        }
    }

    private func fetch(_ request: SubtitleDownloadRequest) async throws -> Data {
        var urlRequest = URLRequest(
            url: request.url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 30
        )
        urlRequest.httpMethod = "GET"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        let redirectDelegate = ExactLoopbackRedirectDelegate(origin: origin)
        let session = URLSession(
            configuration: configuration,
            delegate: redirectDelegate,
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw SubtitleDownloadError.serverRejected
        }
        guard let finalURL = http.url, origin.contains(finalURL) else {
            throw SubtitleDownloadError.leftLoopbackOrigin
        }
        guard data.count <= 50 * 1_024 * 1_024 else {
            throw SubtitleDownloadError.tooLarge
        }
        return data
    }

    private func chooseDestination(for request: SubtitleDownloadRequest) async -> URL? {
        await withCheckedContinuation { continuation in
            let panel = NSSavePanel()
            panel.title = "Save \(request.format.uppercased()) Subtitle"
            panel.prompt = "Save"
            panel.nameFieldStringValue = request.suggestedFilename
            panel.canCreateDirectories = true
            panel.isExtensionHidden = false
            panel.allowsOtherFileTypes = false
            if let type = UTType(filenameExtension: request.format) {
                panel.allowedContentTypes = [type]
            }

            let completion: (NSApplication.ModalResponse) -> Void = { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                panel.beginSheetModal(for: window, completionHandler: completion)
            } else {
                panel.begin(completionHandler: completion)
            }
        }
    }

    private func enforcingExtension(_ format: String, on url: URL) -> URL {
        guard url.pathExtension.lowercased() != format else { return url }
        return url.appendingPathExtension(format)
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = title.contains("saved") ? .informational : .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

private enum SubtitleDownloadError: LocalizedError {
    case serverRejected
    case leftLoopbackOrigin
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .serverRejected:
            return "The local backend did not return a completed subtitle file."
        case .leftLoopbackOrigin:
            return "The download was redirected away from the private local backend."
        case .tooLarge:
            return "The returned subtitle file exceeded the 50 MB safety limit."
        }
    }
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct LatticeWebView: NSViewRepresentable {
    let baseURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(baseURL: baseURL)
    }

    func makeNSView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: Coordinator.downloadHandlerName)
        contentController.addUserScript(
            WKUserScript(
                source: Coordinator.subtitleDownloadBridge,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contentController
        configuration.applicationNameForUserAgent = "LatticeScribe/macOS"
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsMagnification = true
        webView.allowsBackForwardNavigationGestures = false
        webView.underPageBackgroundColor = .windowBackgroundColor
        #if DEBUG
        if #available(macOS 13.3, *) {
            webView.isInspectable = true
        }
        #endif

        context.coordinator.attach(webView)
        context.coordinator.load(baseURL: baseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(baseURL: baseURL)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: Coordinator.downloadHandlerName
        )
        coordinator.detach()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        static let downloadHandlerName = "subtitleDownload"
        static let subtitleDownloadBridge = #"""
        (() => {
          document.addEventListener('click', (event) => {
            const anchor = event.target instanceof Element
              ? event.target.closest('a[href]')
              : null;
            if (!anchor) return;
            let url;
            try { url = new URL(anchor.href, window.location.href); }
            catch (_) { return; }
            if (!url.pathname.startsWith('/api/download/')) return;
            const format = (url.searchParams.get('format') || '').toLowerCase();
            if (format !== 'srt' && format !== 'vtt') return;
            event.preventDefault();
            let originalFilename = '';
            for (const input of document.querySelectorAll('input[type="file"]')) {
              if (input.files && input.files.length > 0) {
                originalFilename = input.files[0].name || '';
                break;
              }
            }
            window.webkit.messageHandlers.subtitleDownload.postMessage({
              url: url.href,
              format,
              originalFilename
            });
          }, true);
        })();
        """#

        private weak var webView: WKWebView?
        private var baseURL: URL
        private var origin: LoopbackOrigin
        private var downloader: DownloadCoordinator
        private var loadedBaseURL: URL?
        private var observers: [NSObjectProtocol] = []

        init(baseURL: URL) {
            guard let origin = LoopbackOrigin(baseURL: baseURL) else {
                preconditionFailure("LatticeWebView requires a 127.0.0.1 loopback URL with an explicit port.")
            }
            self.baseURL = baseURL
            self.origin = origin
            downloader = DownloadCoordinator(origin: origin)
            super.init()
            installCommandObservers()
        }

        func attach(_ webView: WKWebView) {
            self.webView = webView
        }

        func detach() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            webView = nil
        }

        func update(baseURL: URL) {
            guard baseURL != self.baseURL else { return }
            guard let newOrigin = LoopbackOrigin(baseURL: baseURL) else { return }
            self.baseURL = baseURL
            origin = newOrigin
            downloader = DownloadCoordinator(origin: newOrigin)
            load(baseURL: baseURL)
        }

        func load(baseURL: URL) {
            guard loadedBaseURL != baseURL else { return }
            loadedBaseURL = baseURL
            webView?.load(URLRequest(url: baseURL))
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }

            if origin.isSubtitleDownload(url) {
                downloader.handleNavigationDownload(url)
                decisionHandler(.cancel)
                return
            }

            if origin.contains(url) || url.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }

            openExternalIfSafe(url)
            decisionHandler(.cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }
            if origin.contains(url) {
                webView.load(navigationAction.request)
            } else {
                openExternalIfSafe(url)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            runOpenPanelWith parameters: WKOpenPanelParameters,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping ([URL]?) -> Void
        ) {
            guard frame.securityOrigin.protocol == origin.scheme,
                  frame.securityOrigin.host == origin.host,
                  frame.securityOrigin.port == origin.port else {
                completionHandler(nil)
                return
            }

            let panel = NSOpenPanel()
            panel.title = "Choose Audio or Video"
            panel.prompt = "Open"
            panel.canChooseFiles = true
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.resolvesAliases = true
            var allowedTypes: [UTType] = [.audio, .movie]
            // Some FFmpeg-readable containers (notably Matroska/WebM/FLV)
            // do not consistently conform to the broad system movie UTI.
            // Include the formats advertised by the existing web workflow.
            for filenameExtension in [
                "mkv", "webm", "flv", "avi", "wmv", "m4v", "mpg", "mpeg",
                "mp3", "m4a", "aac", "wav", "flac", "ogg", "opus", "wma",
            ] {
                guard let type = UTType(filenameExtension: filenameExtension),
                      !allowedTypes.contains(type) else { continue }
                allowedTypes.append(type)
            }
            panel.allowedContentTypes = allowedTypes
            panel.begin { response in
                completionHandler(response == .OK ? panel.urls : nil)
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == Self.downloadHandlerName,
                  message.frameInfo.isMainFrame,
                  message.frameInfo.securityOrigin.protocol == origin.scheme,
                  message.frameInfo.securityOrigin.host == origin.host,
                  message.frameInfo.securityOrigin.port == origin.port else {
                return
            }
            downloader.handleBridgeMessage(message.body)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        private func installCommandObservers() {
            let center = NotificationCenter.default
            observers.append(
                center.addObserver(
                    forName: .latticeScribeOpenMedia,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.openMediaPicker() }
                }
            )
            observers.append(
                center.addObserver(
                    forName: .latticeScribeReloadInterface,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.webView?.reload() }
                }
            )
            #if DEBUG
            observers.append(
                center.addObserver(
                    forName: .latticeScribeShowWebInspector,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.showWebInspector() }
                }
            )
            #endif
        }

        private func openMediaPicker() {
            let script = #"""
            (() => {
              const input = document.querySelector('input[type="file"]');
              if (!input) return false;
              input.click();
              return true;
            })();
            """#
            webView?.evaluateJavaScript(script) { result, error in
                guard error == nil, (result as? Bool) == true else {
                    NSSound.beep()
                    return
                }
            }
        }

        private func openExternalIfSafe(_ url: URL) {
            guard let scheme = url.scheme?.lowercased(),
                  ["http", "https", "mailto"].contains(scheme) else {
                NSSound.beep()
                return
            }
            NSWorkspace.shared.open(url)
        }

        #if DEBUG
        private func showWebInspector() {
            guard let webView else { return }
            if #available(macOS 13.3, *) {
                webView.isInspectable = true
            }
            let shown = NSApp.sendAction(
                NSSelectorFromString("showWebInspector:"),
                to: nil,
                from: webView
            )
            if !shown {
                let alert = NSAlert()
                alert.messageText = "Web inspection is enabled"
                alert.informativeText = "Open Safari’s Develop menu and choose this LatticeScribe window. This capability is excluded from Release builds."
                alert.runModal()
            }
        }
        #endif
    }
}

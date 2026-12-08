import SwiftUI
import UIKit
import WebKit
import Observation
import HTMLReaderCore

/// Weak proxy avoiding the classic `WKUserContentController` strong retain cycle on `WKScriptMessageHandler`.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

/// Observable controller mediating commands and live state between SwiftUI `ReaderView` and `WKWebView`.
@MainActor
@Observable
final class ReaderWebController {
    fileprivate weak var webView: WKWebView?

    var isLoading: Bool = true
    var estimatedProgress: Double = 0.0
    var outline: [OutlineItem] = []
    var activeHeadingID: String?
    var scrollProgress: Double = 0.0
    var canGoBackInBundle: Bool = false

    var findMatchCount: Int = 0
    var findActiveIndex: Int = 0

    /// Populated when the user taps an external `http(s)` link so `ReaderView` presents `SFSafariViewController`.
    var pendingExternalURL: URL?

    /// Callback triggered when scrolling direction or empty-area tap requests showing/hiding bars.
    var onChromeVisibilityRequest: ((ChromeAction) -> Void)?

    /// Callback triggered when reading progress changes meaningfully.
    var onProgressUpdate: ((Double) -> Void)?

    enum ChromeAction {
        case show
        case hide
        case toggle
    }

    func scrollToHeading(_ id: String) {
        guard let encoded = try? JSONEncoder().encode(id),
              let jsArg = String(data: encoded, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__folioReader && window.__folioReader.scrollToHeading(\(jsArg));")
    }

    func scrollToTop() {
        webView?.evaluateJavaScript("window.scrollTo({ top: 0, behavior: 'smooth' });")
    }

    func goBackInBundle() {
        if webView?.canGoBack == true {
            webView?.goBack()
        }
    }

    func find(_ query: String) {
        guard let encoded = try? JSONEncoder().encode(query),
              let jsArg = String(data: encoded, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("window.__folioReader && window.__folioReader.findInPage(\(jsArg));")
    }

    func findNext() {
        webView?.evaluateJavaScript("window.__folioReader && window.__folioReader.findNext();")
    }

    func findPrevious() {
        webView?.evaluateJavaScript("window.__folioReader && window.__folioReader.findPrevious();")
    }

    func clearFind() {
        findMatchCount = 0
        findActiveIndex = 0
        webView?.evaluateJavaScript("window.__folioReader && window.__folioReader.clearFind();")
    }

    func printDocument(jobName: String) {
        guard let webView else { return }
        DocumentExportService.presentPrintSheet(for: webView, jobName: jobName)
    }

    func exportPDF(title: String) async throws -> URL? {
        guard let webView else { return nil }
        return try await DocumentExportService.exportTemporaryPDF(from: webView, title: title)
    }
}

/// High-performance `WKWebView` SwiftUI wrapper supporting zero-flash theming, security-scoped
/// directory access, live typography injection, TOC extraction, and offline tracker/script blocking.
struct HTMLWebView: UIViewRepresentable {
    let fileURL: URL
    let readAccessDirectoryURL: URL
    let initialScrollProgress: Double
    let preferences: ReadingPreferences
    let systemIsDark: Bool
    let controller: ReaderWebController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller, initialScrollProgress: initialScrollProgress)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = WebViewPrewarmer.shared.processPool
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.allowsInlineMediaPlayback = true

        let contentController = WKUserContentController()
        contentController.add(
            WeakScriptMessageHandler(delegate: context.coordinator),
            name: Coordinator.bridgeHandlerName
        )

        let initialCSS = ReaderStyleEngine.generateCSS(preferences: preferences, systemIsDark: systemIsDark)
        let bootstrapJS = ReaderStyleEngine.bootstrapUserScript(
            initialCSS: initialCSS,
            mobileViewportFit: preferences.mobileViewportFit
        )
        let userScript = WKUserScript(
            source: bootstrapJS,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        contentController.addUserScript(userScript)

        if !preferences.allowRemoteResources,
           let cachedList = WebViewPrewarmer.shared.cachedOfflineRuleList {
            contentController.add(cachedList)
            context.coordinator.appliedAllowRemoteResources = false
        } else {
            context.coordinator.appliedAllowRemoteResources = true
        }

        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.scrollView.keyboardDismissMode = .onDrag

        applySurfaceColors(to: webView)

        context.coordinator.attach(to: webView)
        controller.webView = webView

        context.coordinator.lastAppliedPreferences = preferences
        context.coordinator.lastAppliedSystemIsDark = systemIsDark
        context.coordinator.loadedFileURL = fileURL

        // If offline mode is active and rule list wasn't cached synchronously yet, fetch and load
        if !preferences.allowRemoteResources && WebViewPrewarmer.shared.cachedOfflineRuleList == nil {
            WebViewPrewarmer.shared.fetchOfflineRuleList { [weak webView] list in
                guard let webView else { return }
                if let list {
                    webView.configuration.userContentController.add(list)
                    context.coordinator.appliedAllowRemoteResources = false
                }
                webView.loadFileURL(fileURL, allowingReadAccessTo: readAccessDirectoryURL)
            }
        } else {
            webView.loadFileURL(fileURL, allowingReadAccessTo: readAccessDirectoryURL)
        }

        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        applySurfaceColors(to: webView)

        // Reload if target file URL changed
        if context.coordinator.loadedFileURL != fileURL {
            context.coordinator.loadedFileURL = fileURL
            context.coordinator.didRestoreInitialScroll = false
            webView.loadFileURL(fileURL, allowingReadAccessTo: readAccessDirectoryURL)
            return
        }

        // Update offline content blocker if network resource policy toggled
        if context.coordinator.appliedAllowRemoteResources != preferences.allowRemoteResources {
            context.coordinator.appliedAllowRemoteResources = preferences.allowRemoteResources
            let ucc = webView.configuration.userContentController
            if preferences.allowRemoteResources {
                ucc.removeAllContentRuleLists()
                webView.reload()
            } else {
                WebViewPrewarmer.shared.fetchOfflineRuleList { [weak webView] list in
                    guard let webView else { return }
                    if let list {
                        webView.configuration.userContentController.add(list)
                    }
                    webView.reload()
                }
            }
        }

        // Apply live CSS & user script refresh whenever reading appearance or dark mode changes
        if context.coordinator.lastAppliedPreferences != preferences
            || context.coordinator.lastAppliedSystemIsDark != systemIsDark {
            context.coordinator.lastAppliedPreferences = preferences
            context.coordinator.lastAppliedSystemIsDark = systemIsDark

            let ucc = webView.configuration.userContentController
            ucc.removeAllUserScripts()
            let updatedCSS = ReaderStyleEngine.generateCSS(preferences: preferences, systemIsDark: systemIsDark)
            let bootstrapJS = ReaderStyleEngine.bootstrapUserScript(
                initialCSS: updatedCSS,
                mobileViewportFit: preferences.mobileViewportFit
            )
            ucc.addUserScript(WKUserScript(
                source: bootstrapJS,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            ))

            let liveJS = ReaderStyleEngine.liveStyleUpdateJS(preferences: preferences, systemIsDark: systemIsDark)
            webView.evaluateJavaScript(liveJS, completionHandler: nil)
        }
    }

    private func applySurfaceColors(to webView: WKWebView) {
        let palette = preferences.theme.resolvedPalette(systemIsDark: systemIsDark)
        let bgColor = UIColor(hex: palette.backgroundHex)
        if webView.backgroundColor != bgColor {
            webView.backgroundColor = bgColor
            webView.scrollView.backgroundColor = bgColor
        }
        webView.scrollView.indicatorStyle = palette.isDark ? .white : .black
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let bridgeHandlerName = "folioBridge"

        let controller: ReaderWebController
        let initialScrollProgress: Double

        var loadedFileURL: URL?
        var lastAppliedPreferences: ReadingPreferences?
        var lastAppliedSystemIsDark: Bool?
        var appliedAllowRemoteResources: Bool = false
        var didRestoreInitialScroll: Bool = false

        private var progressObservation: NSKeyValueObservation?
        private var canGoBackObservation: NSKeyValueObservation?

        init(controller: ReaderWebController, initialScrollProgress: Double) {
            self.controller = controller
            self.initialScrollProgress = initialScrollProgress
        }

        func attach(to webView: WKWebView) {
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                let value = wv.estimatedProgress
                Task { @MainActor in
                    self?.controller.estimatedProgress = value
                }
            }
            canGoBackObservation = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                let canBack = wv.canGoBack
                Task { @MainActor in
                    self?.controller.canGoBackInBundle = canBack
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller.isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller.isLoading = false
            controller.canGoBackInBundle = webView.canGoBack

            if !didRestoreInitialScroll && initialScrollProgress > 0.005 {
                didRestoreInitialScroll = true
                let ratioLiteral = String(format: "%.5f", initialScrollProgress)
                webView.evaluateJavaScript(
                    "window.__folioReader && window.__folioReader.restoreScrollProgress(\(ratioLiteral));"
                )
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            controller.isLoading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            controller.isLoading = false
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = url.scheme?.lowercased() ?? ""

            // Allow local files, anchors, inline data/blobs, and about:blank
            if scheme == "file" || scheme == "about" || scheme == "data" || scheme == "blob" {
                decisionHandler(.allow)
                return
            }

            // External web links clicked by user open cleanly in Safari sheet instead of replacing local reader
            if (scheme == "http" || scheme == "https") && navigationAction.navigationType == .linkActivated {
                controller.pendingExternalURL = url
                decisionHandler(.cancel)
                return
            }

            // System schemes like mailto: or tel:
            if navigationAction.navigationType == .linkActivated && UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(appliedAllowRemoteResources ? .allow : .cancel)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == Self.bridgeHandlerName,
                  let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String
            else {
                return
            }

            switch type {
            case "ready":
                if let rawOutline = dict["outline"] as? [[String: Any]] {
                    controller.outline = rawOutline.compactMap { item in
                        guard let id = item["id"] as? String,
                              let title = item["title"] as? String,
                              let level = item["level"] as? Int
                        else { return nil }
                        let ratio = (item["offsetRatio"] as? Double) ?? 0.0
                        return OutlineItem(id: id, title: title, level: level, offsetRatio: ratio)
                    }
                    if controller.activeHeadingID == nil {
                        controller.activeHeadingID = controller.outline.first?.id
                    }
                }
                if let prog = dict["progress"] as? Double {
                    controller.scrollProgress = prog
                }

            case "scroll":
                if let prog = dict["progress"] as? Double {
                    controller.scrollProgress = prog
                    controller.onProgressUpdate?(prog)
                }
                if let activeID = dict["activeHeadingID"] as? String {
                    controller.activeHeadingID = activeID
                }
                if let direction = dict["direction"] as? String {
                    if direction == "down" {
                        controller.onChromeVisibilityRequest?(.hide)
                    } else if direction == "up" {
                        controller.onChromeVisibilityRequest?(.show)
                    }
                }

            case "toggleChrome":
                controller.onChromeVisibilityRequest?(.toggle)

            case "findResult":
                controller.findMatchCount = (dict["count"] as? Int) ?? 0
                controller.findActiveIndex = (dict["activeIndex"] as? Int) ?? 0

            default:
                break
            }
        }
    }
}

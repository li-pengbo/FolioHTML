import Foundation
import WebKit
import HTMLReaderCore

/// Pre-warms the WebKit rendering process on app launch and compiles the native
/// `WKContentRuleList` offline resource blocker so the first HTML document opens without lag.
@MainActor
final class WebViewPrewarmer {
    static let shared = WebViewPrewarmer()

    private static let blockerIdentifier = "com.foliohtml.offline-blocker.v1"

    let processPool = WKProcessPool()
    private(set) var cachedOfflineRuleList: WKContentRuleList?
    private var warmupWebView: WKWebView?
    private var didPrepare = false

    private init() {}

    func prepare() {
        guard !didPrepare else { return }
        didPrepare = true

        // Spin up WebContent XPC process early, then release dummy view after 1.5s
        let config = WKWebViewConfiguration()
        config.processPool = processPool
        let dummy = WKWebView(frame: .zero, configuration: config)
        dummy.loadHTMLString("<!doctype html><title></title>", baseURL: nil)
        self.warmupWebView = dummy

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.warmupWebView = nil
        }

        compileOfflineBlockerIfNeeded()
    }

    func fetchOfflineRuleList(completion: @escaping @MainActor (WKContentRuleList?) -> Void) {
        if let cached = cachedOfflineRuleList {
            completion(cached)
            return
        }
        guard let store = WKContentRuleListStore.default() else {
            completion(nil)
            return
        }
        store.compileContentRuleList(
            forIdentifier: Self.blockerIdentifier,
            encodedContentRuleList: ReaderStyleEngine.offlineContentBlockerJSON
        ) { [weak self] list, _ in
            Task { @MainActor in
                if let list {
                    self?.cachedOfflineRuleList = list
                }
                completion(list)
            }
        }
    }

    private func compileOfflineBlockerIfNeeded() {
        fetchOfflineRuleList { _ in }
    }
}

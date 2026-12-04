import SwiftUI
import WebKit

struct UniversalImportTarget: Hashable, Identifiable {
    var id: String
    var schoolID: String? = nil
    var schoolName: String?
    var displayTitle: String
    var adapterName: String
    var urlString: String
    var engine: TimetableEngineID
    var maintainer: String?
    var sourcePath: String?
}

enum UniversalImportWebError: Error, LocalizedError {
    case webViewNotReady
    case engineNotFound
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .webViewNotReady:
            return "网页尚未加载完成，请稍后再试。"
        case .engineNotFound:
            return "未找到对应的教务解析引擎。"
        case .invalidResponse:
            return "未能读取网页解析结果，请确认已打开个人课表页。"
        }
    }
}

@MainActor
final class UniversalImportWebController: ObservableObject {
    @Published var currentURL: URL?
    @Published var pageTitle: String = ""
    @Published var isLoading: Bool = false
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var loadError: String?
    @Published var prefersDesktopUA: Bool = false

    weak var webView: WKWebView?
    private var initialURL: URL?

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"

    func configureInitialURL(_ url: URL) {
        if initialURL == nil {
            initialURL = url
            currentURL = url
        }
    }

    func load(url: URL) {
        loadError = nil
        currentURL = url
        webView?.load(URLRequest(url: url))
    }

    func reload() {
        loadError = nil
        if let webView {
            if webView.url != nil {
                webView.reload()
            } else if let target = currentURL ?? initialURL {
                webView.load(URLRequest(url: target))
            }
        }
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func toggleDesktopUA() {
        prefersDesktopUA.toggle()
        webView?.customUserAgent = prefersDesktopUA ? Self.desktopUserAgent : nil
        if let target = webView?.url ?? currentURL ?? initialURL {
            load(url: target)
        }
    }

    func clearSessionData() {
        let store = webView?.configuration.websiteDataStore
        store?.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }

    func extract(engine: TimetableEngineID, termId: String? = nil) async throws -> UniversalImportResult {
        guard let webView else {
            throw UniversalImportWebError.webViewNotReady
        }
        let bundle = try UniversalImportCatalog.loadBundledEngines()
        guard let script = UniversalImportCatalog.buildExtractionScript(
            bundle: bundle,
            engine: engine,
            termId: termId
        ) else {
            throw UniversalImportWebError.engineNotFound
        }

        let raw = try await webView.callAsyncJavaScript(
            script,
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8) else {
            throw UniversalImportWebError.invalidResponse
        }
        return try JSONDecoder().decode(UniversalImportResult.self, from: data)
    }
}

struct UniversalImportWebContainer: UIViewRepresentable {
    let initialURL: URL
    @ObservedObject var controller: UniversalImportWebController

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true

        controller.webView = webView
        controller.configureInitialURL(initialURL)
        webView.load(URLRequest(url: initialURL, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        uiView.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) {}
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let controller: UniversalImportWebController

        init(controller: UniversalImportWebController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                controller.isLoading = true
                controller.loadError = nil
                syncNavState(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                controller.isLoading = false
                syncNavState(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(webView: webView, error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(webView: webView, error: error)
        }

        private func handleLoadFailure(webView: WKWebView, error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            Task { @MainActor in
                controller.isLoading = false
                controller.loadError = error.localizedDescription
                syncNavState(from: webView)
            }
        }

        @MainActor
        private func syncNavState(from webView: WKWebView) {
            controller.currentURL = webView.url ?? controller.currentURL
            controller.pageTitle = webView.title ?? ""
            controller.canGoBack = webView.canGoBack
            controller.canGoForward = webView.canGoForward
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil || !(navigationAction.targetFrame?.isMainFrame ?? false) {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            completionHandler()
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            completionHandler(defaultText)
        }
    }
}

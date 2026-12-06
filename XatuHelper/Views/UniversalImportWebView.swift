import SwiftUI
import WebKit

struct UniversalImportTarget: Hashable, Identifiable {
    var id: String
    var schoolID: String? = nil
    var schoolName: String?
    var displayTitle: String
    var adapterName: String
    var urlString: String
    var engine: TimetableEngineID?
    var hasDedicatedScript: Bool = false
    var maintainer: String?
    var sourcePath: String?

    var defaultMode: UniversalImportMode {
        if hasDedicatedScript, let sourcePath, !sourcePath.isEmpty {
            return .dedicated(sourcePath: sourcePath)
        }
        return .universal(engine ?? .zfNew)
    }
}

struct BridgeAlertRequest: Identifiable {
    let id = UUID()
    let title: String
    let content: String
    let confirmText: String
    private var replyHandler: ((Bool) -> Void)?

    init(title: String, content: String, confirmText: String, reply: @escaping (Bool) -> Void) {
        self.title = title
        self.content = content
        self.confirmText = confirmText
        self.replyHandler = reply
    }

    mutating func resolve(_ confirmed: Bool) {
        let handler = replyHandler
        replyHandler = nil
        handler?(confirmed)
    }
}

struct BridgeSelectionRequest: Identifiable {
    let id = UUID()
    let title: String
    let items: [String]
    let defaultIndex: Int
    private var replyHandler: ((Int?) -> Void)?

    init(title: String, items: [String], defaultIndex: Int, reply: @escaping (Int?) -> Void) {
        self.title = title
        self.items = items
        self.defaultIndex = defaultIndex
        self.replyHandler = reply
    }

    mutating func resolve(_ index: Int?) {
        let handler = replyHandler
        replyHandler = nil
        handler?(index)
    }
}

struct BridgePromptRequest: Identifiable {
    let id = UUID()
    let title: String
    let tip: String
    let defaultText: String
    let validatorFnName: String
    private var replyHandler: ((String?) -> Void)?

    init(title: String, tip: String, defaultText: String, validatorFnName: String, reply: @escaping (String?) -> Void) {
        self.title = title
        self.tip = tip
        self.defaultText = defaultText
        self.validatorFnName = validatorFnName
        self.replyHandler = reply
    }

    mutating func resolve(_ text: String?) {
        let handler = replyHandler
        replyHandler = nil
        handler?(text)
    }
}

enum UniversalImportWebError: Error, LocalizedError {
    case webViewNotReady
    case engineNotFound
    case dedicatedScriptNotFound
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .webViewNotReady:
            return "网页尚未加载完成，请稍后再试。"
        case .engineNotFound:
            return "未找到对应的教务解析引擎。"
        case .dedicatedScriptNotFound:
            return "未找到该校的专属适配脚本，可在右上角菜单切换通用引擎重试。"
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
    @Published var liveToastMessage: String?
    @Published var pendingAlert: BridgeAlertRequest?
    @Published var pendingSelection: BridgeSelectionRequest?
    @Published var pendingPrompt: BridgePromptRequest?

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
        cancelPendingInteractions()
        liveToastMessage = nil
        let store = webView?.configuration.websiteDataStore
        store?.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
    }

    func cancelPendingInteractions() {
        if var alert = pendingAlert {
            pendingAlert = nil
            alert.resolve(false)
        }
        if var selection = pendingSelection {
            pendingSelection = nil
            selection.resolve(nil)
        }
        if var prompt = pendingPrompt {
            pendingPrompt = nil
            prompt.resolve(nil)
        }
    }

    func resolvePendingAlert(_ confirmed: Bool) {
        if var alert = pendingAlert {
            pendingAlert = nil
            alert.resolve(confirmed)
        }
    }

    func resolvePendingSelection(_ index: Int?) {
        if var selection = pendingSelection {
            pendingSelection = nil
            selection.resolve(index)
        }
    }

    func resolvePendingPrompt(_ text: String?) {
        if var prompt = pendingPrompt {
            pendingPrompt = nil
            prompt.resolve(text)
        }
    }

    func validatePromptInput(_ text: String, validatorFnName: String) async -> String? {
        let trimmedFn = validatorFnName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFn.isEmpty, let webView else { return nil }
        let script = """
        const fn = (window.__xatuneValidators && window.__xatuneValidators[fnName]) || window[fnName];
        if (typeof fn !== 'function') return '';
        const res = fn(inputText);
        if (typeof res === 'string' && res.trim().length > 0) return res;
        return '';
        """
        do {
            let raw = try await webView.callAsyncJavaScript(
                script,
                arguments: ["fnName": trimmedFn, "inputText": text],
                in: nil,
                contentWorld: .page
            )
            if let message = raw as? String, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return message
            }
        } catch {
            return nil
        }
        return nil
    }

    func extract(engine: TimetableEngineID, termId: String? = nil) async throws -> UniversalImportResult {
        guard let webView else {
            throw UniversalImportWebError.webViewNotReady
        }
        liveToastMessage = nil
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

    func extractDedicated(sourcePath: String) async throws -> UniversalImportResult {
        guard let webView else {
            throw UniversalImportWebError.webViewNotReady
        }
        liveToastMessage = nil
        let enginesBundle = try UniversalImportCatalog.loadBundledEngines()
        let scriptsBundle = try UniversalImportCatalog.loadBundledScripts()
        guard let schoolScript = scriptsBundle.scripts[sourcePath],
              let script = UniversalImportCatalog.buildDedicatedExtractionScript(
                  bundle: enginesBundle,
                  schoolScript: schoolScript
              ) else {
            throw UniversalImportWebError.dedicatedScriptNotFound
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
        config.userContentController.addScriptMessageHandler(
            context.coordinator,
            contentWorld: .page,
            name: "xatuneBridge"
        )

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
        coordinator.cancelPending()
        uiView.configuration.userContentController.removeScriptMessageHandler(
            forName: "xatuneBridge",
            contentWorld: .page
        )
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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
        private let controller: UniversalImportWebController

        init(controller: UniversalImportWebController) {
            self.controller = controller
        }

        func cancelPending() {
            Task { @MainActor in
                controller.cancelPendingInteractions()
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage,
            replyHandler: @escaping (Any?, String?) -> Void
        ) {
            guard message.name == "xatuneBridge",
                  let payload = message.body as? [String: Any],
                  let type = payload["type"] as? String else {
                replyHandler(NSNull(), nil)
                return
            }

            Task { @MainActor in
                switch type {
                case "toast":
                    if let text = payload["message"] as? String, !text.isEmpty {
                        controller.liveToastMessage = text
                    }
                    replyHandler(NSNull(), nil)

                case "alert":
                    let title = (payload["title"] as? String) ?? "提示"
                    let content = (payload["content"] as? String) ?? ""
                    let confirmText = (payload["confirmText"] as? String) ?? "确定"
                    controller.cancelPendingInteractions()
                    controller.pendingAlert = BridgeAlertRequest(
                        title: title,
                        content: content,
                        confirmText: confirmText.isEmpty ? "确定" : confirmText
                    ) { confirmed in
                        replyHandler(confirmed, nil)
                    }

                case "singleSelection":
                    let title = (payload["title"] as? String) ?? "请选择"
                    let items = (payload["items"] as? [String]) ?? []
                    let defaultIndex = (payload["defaultIndex"] as? Int) ?? 0
                    controller.cancelPendingInteractions()
                    controller.pendingSelection = BridgeSelectionRequest(
                        title: title,
                        items: items,
                        defaultIndex: defaultIndex
                    ) { index in
                        if let index {
                            replyHandler(index, nil)
                        } else {
                            replyHandler(NSNull(), nil)
                        }
                    }

                case "prompt":
                    let title = (payload["title"] as? String) ?? "请输入"
                    let tip = (payload["tip"] as? String) ?? ""
                    let defaultText = (payload["defaultText"] as? String) ?? ""
                    let validatorFnName = (payload["validatorFnName"] as? String) ?? ""
                    controller.cancelPendingInteractions()
                    controller.pendingPrompt = BridgePromptRequest(
                        title: title,
                        tip: tip,
                        defaultText: defaultText,
                        validatorFnName: validatorFnName
                    ) { text in
                        if let text {
                            replyHandler(text, nil)
                        } else {
                            replyHandler(NSNull(), nil)
                        }
                    }

                default:
                    replyHandler(NSNull(), nil)
                }
            }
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

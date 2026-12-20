import SwiftUI
import UIKit
import WebKit

/// 学习通深链内置浏览器：自动把 Keychain 中的学习通 Cookie 注入 WKWebsiteDataStore。
struct ChaoxingWebViewSheet: View {
    let title: String
    let urlString: String

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var currentURL: URL?
    @State private var canGoBack = false
    @State private var goBackToken = 0

    private var resolvedURLString: String {
        ChaoxingURLs.resolveWebURL(for: urlString, courses: app.chaoxingCourses)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let errorText {
                    ContentUnavailableView {
                        Label("打不开学习通页面", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorText)
                    }
                } else if let url = URL(string: resolvedURLString) {
                    ChaoxingAuthenticatedWebView(
                        url: url,
                        cookieHeader: app.chaoxingCookieHeaderForWebView(),
                        goBackToken: goBackToken,
                        isLoading: $isLoading,
                        errorText: $errorText,
                        currentURL: $currentURL,
                        canGoBack: $canGoBack
                    )
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView("无效的学习通链接", systemImage: "link.badge.plus")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                    if canGoBack {
                        Button {
                            goBackToken += 1
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .accessibilityLabel("返回上一页")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isLoading {
                        ProgressView()
                    }
                    if let targetURL = currentURL ?? URL(string: resolvedURLString) {
                        Button {
                            openURL(targetURL)
                        } label: {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel("在 Safari 中打开")
                    }
                }
            }
        }
    }
}

private struct ChaoxingAuthenticatedWebView: UIViewRepresentable {
    let url: URL
    let cookieHeader: String?
    let goBackToken: Int
    @Binding var isLoading: Bool
    @Binding var errorText: String?
    @Binding var currentURL: URL?
    @Binding var canGoBack: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView

        let initialURL = Self.upgradedChaoxingURL(from: url) ?? url
        let cookies = cookieHeader.map(ChaoxingCookieHelper.makeHTTPCookies(from:)) ?? []
        guard !cookies.isEmpty else {
            webView.load(URLRequest(url: initialURL))
            return webView
        }

        let store = webView.configuration.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for cookie in cookies {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) {
            webView.load(URLRequest(url: initialURL))
        }
        return webView
    }

    private static func upgradedChaoxingURL(from url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              host == "chaoxing.com" || host.hasSuffix(".chaoxing.com"),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = "https"
        return components.url
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastGoBackToken != goBackToken {
            context.coordinator.lastGoBackToken = goBackToken
            if webView.canGoBack {
                webView.goBack()
            }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.clearPopupRelay()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: ChaoxingAuthenticatedWebView
        weak var webView: WKWebView?
        var lastGoBackToken: Int
        private var relayWebView: WKWebView?
        private var relayDelegate: PopupRelayDelegate?

        init(_ parent: ChaoxingAuthenticatedWebView) {
            self.parent = parent
            self.lastGoBackToken = parent.goBackToken
        }

        func clearPopupRelay() {
            relayWebView?.navigationDelegate = nil
            relayWebView?.stopLoading()
            relayWebView = nil
            relayDelegate = nil
        }

        private func syncNavigationState(from webView: WKWebView) {
            let url = webView.url
            let back = webView.canGoBack
            DispatchQueue.main.async {
                self.parent.currentURL = url
                self.parent.canGoBack = back
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                self.parent.errorText = nil
                self.parent.currentURL = webView.url
                self.parent.canGoBack = webView.canGoBack
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                self.parent.currentURL = webView.url
                self.parent.canGoBack = webView.canGoBack
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            syncNavigationState(from: webView)
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.errorText = error.localizedDescription
                }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            syncNavigationState(from: webView)
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.errorText = error.localizedDescription
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url {
                if let upgraded = ChaoxingAuthenticatedWebView.upgradedChaoxingURL(from: url),
                   navigationAction.targetFrame?.isMainFrame != false {
                    webView.load(Self.replacingURL(in: navigationAction.request, with: upgraded))
                    decisionHandler(.cancel)
                    return
                }
                if !Self.isAllowedWebScheme(url.scheme) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                    decisionHandler(.cancel)
                    return
                }
            }
            // targetFrame == nil 交由 createWebViewWith 处理，避免提前拦截导致 window.open('') 异步跳转失效。
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            let request = navigationAction.request
            let url = request.url
            let urlString = url?.absoluteString ?? ""
            let isPOST = request.httpMethod?.uppercased() == "POST"

            if let url, !Self.isAllowedWebScheme(url.scheme) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return nil
            }

            if isPOST || (!urlString.isEmpty && urlString != "about:blank") {
                if let url, let upgraded = ChaoxingAuthenticatedWebView.upgradedChaoxingURL(from: url) {
                    webView.load(Self.replacingURL(in: request, with: upgraded))
                } else {
                    webView.load(request)
                }
                return nil
            }

            // 兼容学习通页面 `var w = window.open(''); w.location = ...` 异步赋值新窗口地址的写法。
            clearPopupRelay()
            let relay = WKWebView(frame: .zero, configuration: configuration)
            let delegate = PopupRelayDelegate { [weak self, weak webView] nextRequest in
                guard let self, let webView else { return }
                if let nextURL = nextRequest.url, !Self.isAllowedWebScheme(nextURL.scheme) {
                    UIApplication.shared.open(nextURL, options: [:], completionHandler: nil)
                } else if let nextURL = nextRequest.url,
                          let upgraded = ChaoxingAuthenticatedWebView.upgradedChaoxingURL(from: nextURL) {
                    webView.load(Self.replacingURL(in: nextRequest, with: upgraded))
                } else {
                    webView.load(nextRequest)
                }
                self.clearPopupRelay()
            }
            relay.navigationDelegate = delegate
            relay.customUserAgent = webView.customUserAgent
            relayWebView = relay
            relayDelegate = delegate
            return relay
        }

        private static func isAllowedWebScheme(_ scheme: String?) -> Bool {
            guard let scheme = scheme?.lowercased(), !scheme.isEmpty else { return true }
            return ["http", "https", "about", "blob", "data", "javascript"].contains(scheme)
        }

        private static func replacingURL(in request: URLRequest, with url: URL) -> URLRequest {
            var copy = request
            copy.url = url
            return copy
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
                completionHandler()
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                completionHandler(false)
            })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(true)
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { field in
                field.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                completionHandler(nil)
            })
            alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presenter.present(alert, animated: true)
        }

        private func topPresenter(from webView: WKWebView) -> UIViewController? {
            var current = webView.window?.rootViewController
            while let presented = current?.presentedViewController {
                current = presented
            }
            return current
        }
    }

    private final class PopupRelayDelegate: NSObject, WKNavigationDelegate {
        private let onRequest: (URLRequest) -> Void
        private var handled = false

        init(onRequest: @escaping (URLRequest) -> Void) {
            self.onRequest = onRequest
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            let urlString = navigationAction.request.url?.absoluteString ?? ""
            let isPOST = navigationAction.request.httpMethod?.uppercased() == "POST"
            if !handled && (isPOST || (!urlString.isEmpty && urlString != "about:blank")) {
                handled = true
                decisionHandler(.cancel)
                DispatchQueue.main.async {
                    self.onRequest(navigationAction.request)
                }
                return
            }
            decisionHandler(.allow)
        }
    }
}

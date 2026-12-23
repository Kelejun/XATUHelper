import SwiftUI
import WebKit

/// 需要验证码、手机动态码这类网页才走得通的登录，弹一个内置浏览器让用户自己过。
/// 登录成功后把 WKWebView 里的 cookie 搬回 URLSession 的共享存储，后面的请求就能接着用了。
struct CASWebLoginView: UIViewRepresentable {
    struct CapturedCredentials {
        var username: String?
        var password: String?
    }

    let startURL: URL
    /// 成功拿到业务系统会话传 true 及（若捕获到）网页里输入的凭证，用户中途放弃传 false
    var onFinished: (Bool, CapturedCredentials?) -> Void

    private static let messageHandlerName = "casCreds"

    private static let credentialCaptureScript = """
    (function() {
        if (window.__xatuneCredCaptureInstalled) return;
        window.__xatuneCredCaptureInstalled = true;
        function isAuthHost() {
            return location.hostname && location.hostname.indexOf('authserver') !== -1;
        }
        function readFields() {
            if (!isAuthHost()) return null;
            var userInput = document.querySelector('#username, input[name="username"], input[type="text"][id*="user" i]');
            var passInput = document.querySelector('#password, input[name="password"], input[type="password"]');
            var u = userInput && typeof userInput.value === 'string' ? userInput.value.trim() : '';
            var p = passInput && typeof passInput.value === 'string' ? passInput.value : '';
            if (!u && !p) return null;
            return { username: u, password: p };
        }
        function report() {
            try {
                var data = readFields();
                if (data && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                    window.webkit.messageHandlers.\(messageHandlerName).postMessage(data);
                }
            } catch (e) {}
        }
        document.addEventListener('submit', report, true);
        document.addEventListener('change', function(e) {
            if (e && e.target && (e.target.type === 'password' || e.target.id === 'username' || e.target.name === 'username' || e.target.name === 'password')) {
                report();
            }
        }, true);
        document.addEventListener('input', function(e) {
            if (e && e.target && (e.target.type === 'password' || e.target.id === 'username' || e.target.name === 'username' || e.target.name === 'password')) {
                report();
            }
        }, true);
        document.addEventListener('click', function(e) {
            var target = e && e.target;
            if (!target) return;
            var btn = target.closest ? target.closest('button, input[type="submit"], a[id*="login" i], #login_submit') : null;
            if (btn) report();
        }, true);
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let contentController = WKUserContentController()
        let script = WKUserScript(source: Self.credentialCaptureScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        contentController.addUserScript(script)
        contentController.add(WeakScriptMessageHandler(delegate: context.coordinator), name: Self.messageHandlerName)
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true

        CASService.recordDiagnostic("CASWebLoginView 打开 start=\(startURL.host ?? "?")\(startURL.path)")
        CookieVault.sanitizePlainHTTPCookies()

        // 先把陈旧的校园会话 cookie 清掉（保留设备信任与语言 cookie），免得带着过期会话反复弹回登录页
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            let stale = cookies.filter {
                $0.domain.contains("xatu.edu.cn") && !CASService.isPreservedDeviceCookie($0)
            }
            guard !stale.isEmpty else {
                DispatchQueue.main.async { webView.load(URLRequest(url: startURL)) }
                return
            }
            let group = DispatchGroup()
            for cookie in stale {
                group.enter()
                store.delete(cookie) { group.leave() }
            }
            group.notify(queue: .main) {
                webView.load(URLRequest(url: startURL))
            }
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: messageHandlerName)
    }

    private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?
        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let parent: CASWebLoginView
        private var finished = false
        private var capturedUsername: String?
        private var capturedPassword: String?

        init(_ parent: CASWebLoginView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == CASWebLoginView.messageHandlerName,
                  let dict = message.body as? [String: Any] else { return }
            if let user = dict["username"] as? String {
                let trimmed = user.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    capturedUsername = trimmed
                }
            }
            if let pass = dict["password"] as? String, !pass.isEmpty {
                capturedPassword = pass
            }
        }

        /// 落到教务或缴费的页面，说明 ticket 已经换成业务系统会话了，这时候再把 cookie 捞出来
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let host = webView.url?.host ?? "?"
            let path = webView.url?.path ?? ""
            CASService.recordDiagnostic("CASWebLoginView didFinish \(host)\(path)")

            guard !finished,
                  host.contains("jwgl2018") || host.contains("jfpay") else { return }

            finished = true
            let creds: CapturedCredentials?
            if (capturedUsername?.isEmpty == false) || (capturedPassword?.isEmpty == false) {
                creds = CapturedCredentials(username: capturedUsername, password: capturedPassword)
            } else {
                creds = nil
            }
            let hasCapturedPass = !(creds?.password ?? "").isEmpty
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                CookieVault.sanitizePlainHTTPCookies()
                let shared = cookies.filter { $0.domain.contains("xatu.edu.cn") }
                for cookie in shared {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                CookieVault.sanitizePlainHTTPCookies()
                CASService.recordDiagnostic("CASWebLoginView 登录完成 cookies=\(shared.count) hasWebPassword=\(hasCapturedPass)")
                DispatchQueue.main.async {
                    self.parent.onFinished(!shared.isEmpty, creds)
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            CASService.recordDiagnostic("CASWebLoginView didFail: \(Net.describe(error))", isError: false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            CASService.recordDiagnostic("CASWebLoginView didFailProvisional: \(Net.describe(error))", isError: false)
        }
    }
}

struct CASWebLoginSheet: View {
    @EnvironmentObject var app: AppState
    @State private var completionTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            CASWebLoginView(startURL: CASService.loginURL()) { success, captured in
                if success {
                    completionTask = Task { await app.completeWebLogin(capturedCredentials: captured) }
                }
            }
            .id(app.webLoginSessionID)
            .onDisappear { completionTask?.cancel() }
            .ignoresSafeArea(edges: .bottom)
            .overlay {
                if app.isLoading {
                    ProgressView().padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle("在网页里登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { app.cancelWebLogin() }
                }
            }
        }
    }
}

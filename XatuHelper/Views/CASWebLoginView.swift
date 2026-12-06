import SwiftUI
import WebKit

/// 需要验证码、手机动态码这类网页才走得通的登录，弹一个内置浏览器让用户自己过。
/// 登录成功后把 WKWebView 里的 cookie 搬回 URLSession 的共享存储，后面的请求就能接着用了。
struct CASWebLoginView: UIViewRepresentable {
    let startURL: URL
    /// 成功拿到业务系统会话传 true，用户中途放弃传 false
    var onFinished: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true

        // 先把陈旧的校园 cookie 清掉，免得带着过期会话反复弹回登录页
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            let stale = cookies.filter { $0.domain.contains("xatu.edu.cn") }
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

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: CASWebLoginView
        private var finished = false

        init(_ parent: CASWebLoginView) {
            self.parent = parent
        }

        /// 离开 CAS 登录页（落到统一认证成功页或校园业务页）且拿到有效会话 cookie，即完成登录
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished,
                  let url = webView.url,
                  let rawHost = url.host else { return }
            let host = rawHost.lowercased()
            let path = url.path.lowercased()
            let isCampusHost = host == "xatu.edu.cn" || host.hasSuffix(".xatu.edu.cn")
            guard isCampusHost else { return }

            let landedOnBusinessHost = !host.contains("authserver")
            let landedOnCASHome = host.contains("authserver") && !path.contains("/login")
            guard landedOnBusinessHost || landedOnCASHome else { return }

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let shared = cookies.filter { $0.domain.lowercased().contains("xatu.edu.cn") }
                let hasValidSession = landedOnBusinessHost
                    ? !shared.isEmpty
                    : CASService.hasActiveSessionCookie(in: shared)
                guard hasValidSession else { return }

                DispatchQueue.main.async {
                    guard !self.finished else { return }
                    self.finished = true
                    for cookie in shared {
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                    self.parent.onFinished(true)
                }
            }
        }
    }
}

struct CASWebLoginSheet: View {
    @EnvironmentObject var app: AppState
    @State private var completionTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            CASWebLoginView(startURL: CASService.loginURL()) { success in
                if success {
                    completionTask = Task { await app.completeWebLogin() }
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

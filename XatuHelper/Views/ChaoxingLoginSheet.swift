import SwiftUI
import WebKit

/// 学习通网页登录容器：主动清理旧 Cookie、自动切到账号密码/短信登录并双检测捕获 `_uid` 会话。
struct ChaoxingLoginWebView: UIViewRepresentable {
    let reloadToken: Int
    var onCaptured: (String, String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.start(webView: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: ChaoxingURLs.loginURL))
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: ChaoxingLoginWebView
        private weak var webView: WKWebView?
        private var finished = false
        private var injectedFlipScript = false
        private var pollingTask: Task<Void, Never>?
        private var isProbing = false
        var lastReloadToken: Int

        init(_ parent: ChaoxingLoginWebView) {
            self.parent = parent
            self.lastReloadToken = parent.reloadToken
        }

        deinit {
            pollingTask?.cancel()
        }

        func start(webView: WKWebView) {
            self.webView = webView
            let store = webView.configuration.websiteDataStore.httpCookieStore
            store.getAllCookies { cookies in
                let stale = cookies.filter { ChaoxingCookieHelper.isChaoxingDomain($0.domain) }
                guard !stale.isEmpty else {
                    DispatchQueue.main.async {
                        webView.load(URLRequest(url: ChaoxingURLs.loginURL))
                        self.startPolling()
                    }
                    return
                }
                let group = DispatchGroup()
                for cookie in stale {
                    group.enter()
                    store.delete(cookie) { group.leave() }
                }
                group.notify(queue: .main) {
                    webView.load(URLRequest(url: ChaoxingURLs.loginURL))
                    self.startPolling()
                }
            }
        }

        func stopPolling() {
            pollingTask?.cancel()
            pollingTask = nil
        }

        private func startPolling() {
            stopPolling()
            pollingTask = Task { @MainActor [weak self] in
                while let self, !Task.isCancelled, !self.finished {
                    try? await Task.sleep(for: .milliseconds(1200))
                    guard !Task.isCancelled, !self.finished else { break }
                    await self.checkSession(verifyRemotely: true)
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            if let host = webView.url?.host?.lowercased(), host.contains("passport2.chaoxing.com") {
                if !injectedFlipScript {
                    injectedFlipScript = true
                    let script = """
                    (() => {
                      const qr = document.querySelector('.qrCodeBox, #qrCodeLogin');
                      const btn = document.querySelector('.changeImg');
                      if (btn && (!qr || qr.offsetParent !== null)) {
                        btn.click();
                      }
                    })();
                    """
                    webView.evaluateJavaScript(script, completionHandler: nil)
                }
            }

            Task { @MainActor [weak self] in
                await self?.checkSession(verifyRemotely: false)
            }
        }

        @MainActor
        private func checkSession(verifyRemotely: Bool) async {
            guard !finished, !isProbing, let webView else { return }
            isProbing = true
            defer { isProbing = false }

            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            guard let session = ChaoxingCookieHelper.extractSession(from: cookies) else {
                return
            }

            let currentURL = webView.url?.absoluteString ?? ""
            let leftLoginPage = !currentURL.isEmpty && !currentURL.contains("passport2.chaoxing.com/login")

            if leftLoginPage {
                finish(cookieHeader: session.cookieHeader, uid: session.uid)
                return
            }

            guard verifyRemotely else { return }
            let verified = (try? await ChaoxingClient(cookieHeader: session.cookieHeader).verifySession()) ?? false
            if verified {
                finish(cookieHeader: session.cookieHeader, uid: session.uid)
            }
        }

        @MainActor
        private func finish(cookieHeader: String, uid: String) {
            guard !finished else { return }
            finished = true
            stopPolling()
            parent.onCaptured(cookieHeader, uid)
        }
    }
}

/// 学习通登录弹窗，支持网页登录与手动粘贴 Cookie。
struct ChaoxingLoginSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var reloadToken = 0
    @State private var isCompleting = false
    @State private var showingPasteSheet = false
    @State private var pastedCookieText = ""
    @State private var pasteError: String?
    @State private var isVerifyingPaste = false

    var body: some View {
        NavigationStack {
            ChaoxingLoginWebView(reloadToken: reloadToken) { cookieHeader, uid in
                guard !isCompleting else { return }
                isCompleting = true
                Task {
                    await app.completeChaoxingLogin(cookieHeader: cookieHeader, uidHint: uid)
                    await MainActor.run {
                        isCompleting = false
                        dismiss()
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .overlay {
                if isCompleting || isVerifyingPaste {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(isVerifyingPaste ? "正在验证 Cookie…" : "正在同步学习通数据…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: XRadius.callout, style: .continuous))
                }
            }
            .navigationTitle("登录学习通")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        reloadToken += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新登录页")

                    Menu {
                        Button {
                            pasteError = nil
                            showingPasteSheet = true
                        } label: {
                            Label("粘贴 Cookie 登录", systemImage: "doc.on.clipboard")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("更多登录方式")
                }
            }
            .sheet(isPresented: $showingPasteSheet) {
                pasteCookieSheet
            }
        }
    }

    private var pasteCookieSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 10) {
                            XCardHeader(
                                systemName: "doc.on.clipboard",
                                tint: .teal,
                                title: "学习通 Cookie",
                                showsChevron: false
                            )

                            TextEditor(text: $pastedCookieText)
                                .font(.caption.monospaced())
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 140)
                                .padding(8)
                                .background(
                                    Color(.tertiarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                                )
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(tint: .teal, tintStrength: 0.06, cornerRadius: XRadius.card)

                        Text("支持从浏览器开发者工具复制完整 Cookie 请求头（须包含 _uid）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }

                    if let pasteError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.red)
                            Text(pasteError)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(tint: .red, tintStrength: 0.09, cornerRadius: XRadius.callout)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .teal, secondaryColor: .cyan, height: 180)
                        .opacity(0.8)
                }
            }
            .navigationTitle("粘贴 Cookie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingPasteSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("验证并登录") {
                        Task { await submitPastedCookie() }
                    }
                    .disabled(pastedCookieText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isVerifyingPaste)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    @MainActor
    private func submitPastedCookie() async {
        pasteError = nil
        guard let parsed = ChaoxingCookieHelper.parsePastedCookieHeader(pastedCookieText) else {
            pasteError = "未识别到有效的 _uid Cookie，请确认已复制完整请求头。"
            return
        }
        isVerifyingPaste = true
        defer { isVerifyingPaste = false }
        do {
            let valid = try await ChaoxingClient(cookieHeader: parsed.cookieHeader).verifySession()
            guard valid else {
                pasteError = "Cookie 无法通过学习通课程接口校验，请重新获取。"
                return
            }
            showingPasteSheet = false
            await app.completeChaoxingLogin(cookieHeader: parsed.cookieHeader, uidHint: parsed.uid)
            dismiss()
        } catch {
            pasteError = error.localizedDescription
        }
    }
}

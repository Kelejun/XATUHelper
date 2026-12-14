import SwiftUI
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

    var body: some View {
        NavigationStack {
            Group {
                if let errorText {
                    ContentUnavailableView {
                        Label("打不开学习通页面", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorText)
                    }
                } else if let url = URL(string: urlString) {
                    ChaoxingAuthenticatedWebView(
                        url: url,
                        cookieHeader: app.chaoxingCookieHeaderForWebView(),
                        isLoading: $isLoading,
                        errorText: $errorText
                    )
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView("无效的学习通链接", systemImage: "link.badge.plus")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isLoading {
                        ProgressView()
                    }
                    if let url = URL(string: urlString) {
                        Button {
                            openURL(url)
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
    @Binding var isLoading: Bool
    @Binding var errorText: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.customUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        let cookies = cookieHeader.map(ChaoxingCookieHelper.makeHTTPCookies(from:)) ?? []
        guard !cookies.isEmpty else {
            webView.load(URLRequest(url: url))
            return webView
        }

        let store = webView.configuration.websiteDataStore.httpCookieStore
        let group = DispatchGroup()
        for cookie in cookies {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: ChaoxingAuthenticatedWebView

        init(_ parent: ChaoxingAuthenticatedWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = true
                self.parent.errorText = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.errorText = error.localizedDescription
                }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async {
                self.parent.isLoading = false
                if (error as NSError).code != NSURLErrorCancelled {
                    self.parent.errorText = error.localizedDescription
                }
            }
        }
    }
}

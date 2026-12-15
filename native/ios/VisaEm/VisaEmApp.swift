import SwiftUI
import WebKit

private let appURL = URL(string: "https://draconzmea-maker.github.io/visa-em/")!

@main
struct VisaEmApp: App {
    var body: some Scene {
        WindowGroup { WebScreen().ignoresSafeArea() }
    }
}

struct WebScreen: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.load(URLRequest(url: appURL))
        context.coordinator.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        weak var webView: WKWebView?

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.scheme == "https" && url.host == appURL.host && url.path.hasPrefix("/visa-em/") {
                decisionHandler(.allow)
            } else if url.scheme == "about" {
                decisionHandler(.allow)
            } else {
                if action.navigationType == .linkActivated { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            }
        }

        @available(iOS 15.0, *)
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            let trusted = origin.protocol == "https" && origin.host == appURL.host
            decisionHandler(trusted && type == .camera ? .prompt : .deny)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) { showOffline(webView) }

        private func showOffline(_ webView: WKWebView) {
            let html = """
            <meta name="viewport" content="width=device-width, initial-scale=1"><body style="font:18px system-ui;background:#170b18;color:#efd6a1;padding:36px;text-align:center"><h1>Виза Эм</h1><p>Нет подключения к интернету. Для проверки виз нужен сервер.</p><button style="font:inherit;padding:14px" onclick="location.href='https://draconzmea-maker.github.io/visa-em/'">Повторить</button></body>
            """
            webView.loadHTMLString(html, baseURL: nil)
        }
    }
}

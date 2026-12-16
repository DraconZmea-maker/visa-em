import SwiftUI
import UIKit
import WebKit

private let appURL = URL(string: "https://draconzmea-maker.github.io/visa-em/")!

@main struct VisaEmApp: App {
    var body: some Scene { WindowGroup { WebScreen().ignoresSafeArea() } }
}

struct WebScreen: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func updateUIView(_ view: UIView, context: Context) {}

    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        holder.backgroundColor = UIColor(red: 0.08, green: 0.04, blue: 0.10, alpha: 1)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Supabase session remains on disk.
        config.allowsInlineMediaPlayback = true
        let script = """
        (function(){
          function report(s){try{window.webkit.messageHandlers.visaDiagnostic.postMessage(String(s).slice(0,400))}catch(_){}}
          window.addEventListener('error',function(e){
            if(e instanceof ErrorEvent) report('JavaScript: '+e.message+' '+e.filename+':'+e.lineno);
            else if(e.target && /^(SCRIPT|LINK)$/.test(e.target.tagName)) report('Не загружен ресурс: '+(e.target.src||e.target.href));
          },true);
          window.addEventListener('unhandledrejection',function(e){report('Promise: '+(e.reason?.message||e.reason))});
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(context.coordinator, name: "visaDiagnostic")
        let web = WKWebView(frame: .zero, configuration: config)
        web.backgroundColor = holder.backgroundColor
        web.isOpaque = false
        web.uiDelegate = context.coordinator
        web.navigationDelegate = context.coordinator
        web.scrollView.contentInsetAdjustmentBehavior = .never
        holder.addSubview(web)
        web.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: holder.topAnchor), web.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: holder.leadingAnchor), web.trailingAnchor.constraint(equalTo: holder.trailingAnchor)
        ])
        let panel = UIView()
        panel.backgroundColor = holder.backgroundColor
        let title = UILabel()
        title.text = "Виза Эм"
        title.textColor = UIColor(red: 0.93, green: 0.81, blue: 0.59, alpha: 1)
        title.font = .boldSystemFont(ofSize: 29)
        title.textAlignment = .center
        let detail = UILabel()
        detail.text = "Загрузка приложения…"
        detail.textColor = title.textColor
        detail.font = .systemFont(ofSize: 16)
        detail.textAlignment = .center
        detail.numberOfLines = 0
        let retry = UIButton(type: .system)
        retry.setTitle("Повторить загрузку", for: .normal)
        retry.tintColor = title.textColor
        retry.addTarget(context.coordinator, action: #selector(Coordinator.retry), for: .touchUpInside)
        retry.isHidden = true
        let local = UIButton(type: .system)
        local.setTitle("Открыть встроенную копию", for: .normal)
        local.tintColor = title.textColor
        local.addTarget(context.coordinator, action: #selector(Coordinator.openLocal), for: .touchUpInside)
        local.isHidden = true
        let stack = UIStackView(arrangedSubviews: [title, detail, retry, local])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 22
        holder.addSubview(panel)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            panel.topAnchor.constraint(equalTo: holder.topAnchor), panel.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            panel.leadingAnchor.constraint(equalTo: holder.leadingAnchor), panel.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -28)
        ])
        context.coordinator.webView = web
        context.coordinator.panel = panel
        context.coordinator.detail = detail
        context.coordinator.retryButton = retry
        context.coordinator.localButton = local
        context.coordinator.loadRemote()
        return holder
    }

    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        weak var panel: UIView?
        weak var detail: UILabel?
        weak var retryButton: UIButton?
        weak var localButton: UIButton?
        private var lastError = ""
        private var generation = 0

        func loadRemote() {
            generation += 1
            let current = generation
            lastError = ""
            show("Загрузка приложения…", actions: false)
            // Clear old PWA code without removing Supabase Auth localStorage or cookies.
            let types: Set<String> = [WKWebsiteDataTypeServiceWorkerRegistrations,
                                      WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
                guard let self, self.generation == current else { return }
                self.webView?.load(URLRequest(url: appURL, cachePolicy: .reloadIgnoringLocalCacheData))
                self.watch(current)
            }
        }
        private func watch(_ current: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                guard let self, self.generation == current, self.panel?.isHidden == false else { return }
                self.checkReady(final: true)
            }
        }
        private func checkReady(final: Bool) {
            webView?.evaluateJavaScript("document.getElementById('root')?.children.length || 0") { [weak self] result, error in
                guard let self else { return }
                if let count = result as? Int, count > 0 { self.panel?.isHidden = true }
                else if final {
                    let reason = self.lastError.isEmpty ? (error?.localizedDescription ?? "Проверьте соединение и повторите загрузку.") : self.lastError
                    self.show("Не удалось открыть интерфейс. " + reason, actions: true)
                }
            }
        }
        private func show(_ message: String, actions: Bool) {
            panel?.isHidden = false
            detail?.text = message
            retryButton?.isHidden = !actions
            localButton?.isHidden = !actions || Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") == nil
        }
        @objc func retry() { loadRemote() }
        @objc func openLocal() {
            guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
                show("Встроенные ресурсы не найдены.", actions: true)
                return
            }
            generation += 1
            show("Открывается встроенная копия. Для проверки виз нужен сервер.", actions: false)
            webView?.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            watch(generation)
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if let text = message.body as? String { lastError = String(text.prefix(400)) }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.checkReady(final: false) }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            show("Ошибка сети: " + error.localizedDescription, actions: true)
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            show("Ошибка загрузки: " + error.localizedDescription, actions: true)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            show("Веб-процесс завершился. Повторите загрузку.", actions: true)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            let remote = url.scheme == "https" && url.host == appURL.host && url.path.hasPrefix("/visa-em/")
            let local = url.isFileURL && url.path.hasPrefix(Bundle.main.bundlePath + "/web/")
            if remote || local || url.scheme == "about" { decisionHandler(.allow) }
            else {
                if action.navigationType == .linkActivated { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            }
        }
        @available(iOS 15.0, *)
        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(origin.protocol == "https" && origin.host == appURL.host && type == .camera ? .prompt : .deny)
        }
    }
}

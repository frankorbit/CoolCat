import AppKit
import WebKit

// Keep the original garage alive when the player collapses the shortcut.
// Only a bundled top-level page may talk to the native Xiaoju client.
final class BreakerWindow: NSWindow, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private let web = WKWebView()
    private let page: URL
    private let cloud: CloudVisitClient
    private let shop: () -> Void
    private var ready = false
    private var loadTimeout: DispatchWorkItem?
    private var loadError: NSStackView?

    init(cloud: CloudVisitClient, shop: @escaping () -> Void) {
        self.cloud = cloud
        self.shop = shop
        // Bundle.resourceURL may be relative to the .app, whereas WebKit
        // reports an absolute file URL for the same page.
        page = (Bundle.main.resourceURL ?? Bundle.main.bundleURL)
            .appendingPathComponent("Breaker/index.html").absoluteURL
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width = min(1360, area.width * 0.94), height = min(900, area.height * 0.88)
        super.init(contentRect: NSRect(x: area.midX-width/2, y: area.midY-height/2, width: width, height: height),
                   styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        title = "CoolCat · 桌面破坏赛"
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: min(width, 720), height: min(height, 480))
        setFrameAutosaveName("CoolCat.Breaker")
        contentView = web
        web.navigationDelegate = self
        web.uiDelegate = self
        web.configuration.userContentController.add(self, name: "breaker")
        cloud.onBreaker = { [weak self] _ in self?.sync() }
        loadGarage()
    }

    @objc private func loadGarage() {
        ready = false
        loadError?.removeFromSuperview()
        loadError = nil
        loadTimeout?.cancel()
        guard FileManager.default.isReadableFile(atPath: page.path) else {
            showLoadError("缺少车库文件，请重新安装完整的 CoolCat。")
            return
        }
        let timeout = DispatchWorkItem { [weak self] in
            self?.showLoadError("车库加载超时，请重试。")
        }
        loadTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    private func showLoadError(_ text: String) {
        guard !ready, loadError == nil else { return }
        loadTimeout?.cancel()
        let message = NSTextField(labelWithString: text)
        let retry = NSButton(title: "重新加载", target: self, action: #selector(loadGarage))
        let stack = NSStackView(views: [message, retry])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        web.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: web.centerXAnchor),
                                     stack.centerYAnchor.constraint(equalTo: web.centerYAnchor)])
        loadError = stack
    }

    func present() {
        cloud.refreshSocial()
        if isMiniaturized { deminiaturize(nil) }
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        sync()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadGarage() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url?.absoluteURL == page ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.beginSheetModal(for: self) { completionHandler($0 == .OK ? panel.urls : nil) }
    }

    private func sync() {
        guard ready, isVisible else { return }
        let state: Any = cloud.breaker.map { $0 as Any } ?? NSNull()
        web.callAsyncJavaScript("window.breakerState(state)", arguments: ["state": state], in: nil, in: .page) { _ in }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, web.url?.absoluteURL == page, let text = message.body as? String,
              text.utf8.count < 16384, let request = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let action = request["action"] as? String else { return }
        switch action {
        case "ready":
            loadTimeout?.cancel()
            loadError?.removeFromSuperview()
            loadError = nil
            ready = true
            sync()
        case "shop": shop()
        case "export":
            guard let blueprint = request["blueprint"] as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: blueprint, options: .prettyPrinted) else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "CoolCat-Car.json"
            panel.beginSheetModal(for: self) { result in
                guard result == .OK, let url = panel.url else { return }
                do { try data.write(to: url, options: .atomic) } catch { NSApp.presentError(error) }
            }
        case "invite","accept","decline","bet","replay":
            guard let seq = request["seq"] as? Int else { return }
            var body = request
            body["seq"] = nil
            body["op"] = "breaker"
            cloud.battleCommand(body) { [weak self] result in
                let reply: Any
                switch result {
                case .success(let data): reply = (try? JSONSerialization.jsonObject(with: data)) ?? NSNull()
                case .failure(let error): reply = ["error": error.localizedDescription]
                }
                self?.web.callAsyncJavaScript("window.breakerReply(seq,reply)", arguments: ["seq":seq,"reply":reply],
                                              in:nil, in:.page) { _ in }
            }
        default: break
        }
    }
}

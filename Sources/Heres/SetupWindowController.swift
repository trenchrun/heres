import AppKit
import WebKit

/// Owns the setup assistant's window and its page.
@MainActor
final class SetupWindowController: NSWindowController {
    private let webView: WKWebView

    init(bridge: SettingsBridge) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        webView = WebView.make(webRoot: Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true), page: "setup.html", handler: bridge)
        window.contentView = webView
        super.init(window: window)
        shouldCascadeWindows = false
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SetupWindowController is created in code")
    }

    var isVisible: Bool { window?.isVisible ?? false }

    /// Loads `setup.html?reason=<reason>` afresh and brings the window forward; only brings it forward when visible.
    func show(reason: SetupReason) {
        guard let window else { return }
        if !window.isVisible {
            window.title = reason == .first ? "Welcome to Heres" : "Set Up Heres"
            webView.load(URLRequest(url: SchemeHandler.url("setup.html?reason=\(reason.rawValue)")))
        }
        showWindow(nil)
    }
}

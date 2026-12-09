import AppKit
import WebKit

/// Owns the Settings window and the page in it.
@MainActor
final class SettingsWindowController: NSWindowController {
    private static let autosaveName = "settings"

    private let webView: WKWebView

    init(bridge: SettingsBridge) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 720),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.contentMinSize = NSSize(width: 480, height: 600)
        window.isReleasedWhenClosed = false
        webView = WebView.make(webRoot: Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true), page: "settings.html", handler: bridge)
        window.contentView = webView
        super.init(window: window)
        shouldCascadeWindows = false
        // set on the controller: init(window:) clears an autosave name set on the window
        if !window.setFrameUsingName(Self.autosaveName) { window.center() }
        windowFrameAutosaveName = Self.autosaveName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController is created in code")
    }

    /// Loads the page afresh, with a query item for each flag that is true, and brings the window to the front; only brings it forward when visible.
    func show(first: Bool, chooseMode: Bool) {
        guard let window else { return }
        if !window.isVisible {
            let flags = [(first, "first"), (chooseMode, "chooseMode")].filter(\.0).map(\.1)
            let page = flags.isEmpty ? "settings.html" : "settings.html?" + flags.joined(separator: "&")
            webView.load(URLRequest(url: SchemeHandler.url(page)))
        }
        showWindow(nil)
    }
}

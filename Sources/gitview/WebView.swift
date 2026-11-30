import WebKit

/// Builds the web view that shows the web UI, served from a web root through the `gitview://` scheme.
@MainActor
enum WebView {
    /// Returns a web view with the scheme handler and the bridge registered, loading the UI's index page.
    static func make(webRoot: URL, bridge: Bridge) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(SchemeHandler(webRoot: webRoot), forURLScheme: SchemeHandler.scheme)
        configuration.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: Bridge.name)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        bridge.webView = webView
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.load(URLRequest(url: SchemeHandler.indexURL))
        return webView
    }
}

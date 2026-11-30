import WebKit

/// Builds the web view that shows the web UI, served from a web root through the `gitview://` scheme.
@MainActor
enum WebView {
    /// Returns a web view with the scheme handler registered, loading the UI's index page.
    static func make(webRoot: URL) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(SchemeHandler(webRoot: webRoot), forURLScheme: SchemeHandler.scheme)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.load(URLRequest(url: SchemeHandler.indexURL))
        return webView
    }
}

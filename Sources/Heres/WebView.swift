import WebKit

/// Builds the web view that shows a page of the web UI, served from a web root through the `heres://` scheme.
@MainActor
enum WebView {
    /// Returns a web view with the scheme handler and `handler` registered as `heres`, loading `page` under the web root.
    static func make(webRoot: URL, page: String, handler: some WKScriptMessageHandlerWithReply) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(SchemeHandler(webRoot: webRoot), forURLScheme: SchemeHandler.scheme)
        configuration.userContentController.addScriptMessageHandler(handler, contentWorld: .page, name: Bridge.name)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.load(URLRequest(url: SchemeHandler.url(page)))
        return webView
    }
}

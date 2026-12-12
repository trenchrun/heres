import AppKit
import GitCore
import WebKit

/// What a preview side reached, as the page's `preview` event carries it.
enum PreviewState: String {
    case loading, loaded, failed, stopped
}

/// A preview side's state for the page, with the address and title it loaded or the failure's message.
struct PreviewEvent: Equatable {
    let side: PreviewSide
    let state: PreviewState
    let address: String?
    let title: String?
    let message: String?
}

/// A worktree page's website preview: two web views over the page, which follow each other.
@MainActor
final class SitePreview {
    /// The container over the page's web view; it holds the sides and passes other clicks to the page.
    let view: NSView
    private static let world = WKContentWorld.world(name: "HeresPreview")
    private static let messageName = "heresPreview"
    private static let blank = URL(string: "about:blank")!

    private let client: GitClient
    private weak var page: WKWebView?
    private let onEvent: @MainActor (PreviewEvent) -> Void
    private var panes: [PreviewSide: PreviewPane] = [:]
    private var sync = PreviewSync()
    // the sides the latest request gave a frame
    private var framed: Set<PreviewSide> = []
    private var scriptFailure: String?
    private var isClosed = false

    init(client: GitClient, page: WKWebView, onEvent: @escaping @MainActor (PreviewEvent) -> Void) {
        self.client = client
        self.page = page
        self.onEvent = onEvent
        view = PassThroughView()
    }

    /// Places, scales and loads the sides a request gives; the sides it leaves out hide and load a blank page.
    func show(_ request: PreviewRequest) {
        guard !isClosed, !(request.frames.isEmpty && panes.isEmpty) else { return }
        if panes.isEmpty && scriptFailure == nil { makePanes() }
        if let scriptFailure {
            for frame in request.frames {
                onEvent(PreviewEvent(side: frame.side, state: .failed, address: nil, title: nil, message: scriptFailure))
            }
            return
        }
        framed = Set(request.frames.map(\.side))
        let pageZoom = page?.pageZoom ?? 1
        for (side, pane) in panes {
            guard let frame = request.frames.first(where: { $0.side == side }) else {
                pane.isVisible = false
                if pane.requested != nil {
                    pane.requested = nil
                    pane.host = nil
                    pane.webView.load(URLRequest(url: Self.blank))
                }
                continue
            }
            let rectangle = PreviewGeometry.rectangle(of: frame, pageZoom: pageZoom)
            pane.webView.frame = rectangle
            pane.webView.pageZoom = PreviewGeometry.zoom(width: rectangle.width, siteWidth: request.siteWidth)
            pane.isVisible = frame.visible
            guard frame.url != pane.requested || request.pick != pane.pick else { continue }
            pane.requested = frame.url
            pane.pick = request.pick
            load(frame.url, in: pane)
        }
    }

    /// Goes back, forward or reloads in both sides; a side loading, or down after a failure or a stop, loads the page it last started again.
    func perform(_ command: PreviewCommand) {
        for (side, pane) in panes where framed.contains(side) {
            let webView = pane.webView
            switch command {
            case .back, .forward:
                let list = webView.backForwardList
                guard let item = command == .back ? list.backItem : list.forwardItem, item.url.scheme == SiteLocation.scheme else { continue }
                // the side's host is that of the URL it's asked to load, before the load starts
                pane.host = item.url.host?.lowercased()
                pane.isDown = false
                sync.requested(side, address: PreviewAddress.of(item.url))
                webView.go(to: item)
                onEvent(PreviewEvent(side: side, state: .loading, address: PreviewAddress.of(item.url), title: nil, message: nil))
            case .reload:
                let reloaded = PreviewReload.url(
                    loading: webView.isLoading, down: pane.isDown, started: pane.started, committed: pane.lastURL, requested: pane.requested
                )
                if let url = reloaded {
                    load(url, in: pane)
                } else if let url = webView.url {
                    pane.isDown = false
                    webView.reload()
                    onEvent(PreviewEvent(side: side, state: .loading, address: PreviewAddress.of(url), title: nil, message: nil))
                }
            }
        }
    }

    /// The side's web view while it shows a page: framed by the latest request, shown, and not down.
    func shownWebView(_ side: PreviewSide) -> WKWebView? {
        guard framed.contains(side), let pane = panes[side], pane.isVisible, !pane.isDown else { return nil }
        return pane.webView
    }

    /// Stops both sides' pages and releases their views, as the page closes.
    func close() {
        isClosed = true
        for pane in panes.values {
            pane.webView.stopLoading()
            pane.webView.navigationDelegate = nil
            pane.webView.uiDelegate = nil
            pane.webView.configuration.userContentController.removeAllScriptMessageHandlers()
            pane.webView.removeFromSuperview()
        }
        panes = [:]
    }

    private func makePanes() {
        let source: String
        do {
            source = try String(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("web/js/preview-agent.js"), encoding: .utf8)
        } catch {
            scriptFailure = "The website preview's script couldn't be read: \(error.localizedDescription)"
            return
        }
        let store = WKWebsiteDataStore.nonPersistent(), handler = SiteSchemeHandler(client: client)
        for side in PreviewSide.allCases {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = store
            configuration.setURLSchemeHandler(handler, forURLScheme: SiteLocation.scheme)
            let script = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world)
            configuration.userContentController.addUserScript(script)
            let pane = PreviewPane(side: side, configuration: configuration, owner: self)
            configuration.userContentController.add(WeakMessageHandler(pane), contentWorld: Self.world, name: Self.messageName)
            view.addSubview(pane.webView)
            panes[side] = pane
        }
    }

    // a side still loading may be stuck in a script that never returns, so its next load gets a new web view and process
    private func renewIfLoading(_ pane: PreviewPane) {
        guard pane.webView.isLoading else { return }
        let old = pane.webView
        old.stopLoading()
        old.navigationDelegate = nil
        old.uiDelegate = nil
        pane.webView = pane.makeWebView()
        pane.webView.frame = old.frame
        pane.webView.pageZoom = old.pageZoom
        view.replaceSubview(old, with: pane.webView)
    }

    private func load(_ url: URL, in pane: PreviewPane) {
        renewIfLoading(pane)
        let address = PreviewAddress.of(url)
        pane.host = url.host?.lowercased()
        pane.isDown = false
        sync.requested(pane.side, address: address)
        pane.webView.load(URLRequest(url: url))
        onEvent(PreviewEvent(side: pane.side, state: .loading, address: address, title: nil, message: nil))
    }

    private func scroll(_ side: PreviewSide, to point: CGPoint) {
        panes[side]?.webView.callAsyncJavaScript(
            "globalThis.heresPreview?.scrollTo(x, y)", arguments: ["x": Double(point.x), "y": Double(point.y)], in: nil, in: Self.world, completionHandler: nil
        )
    }

    fileprivate func received(_ message: PreviewMessage, from pane: PreviewPane) {
        let side = pane.side
        switch message {
        case .location(let address, let title):
            onEvent(PreviewEvent(side: side, state: .loaded, address: address, title: title, message: nil))
            if let follow = sync.reported(side, address: address), framed.contains(side.other), let other = panes[side.other],
               let host = other.host, let url = URL(string: SiteLocation.scheme + "://" + host + follow) {
                load(url, in: other)
            }
            // a same-document navigation finishes without didFinish
            if !pane.webView.isLoading { finished(pane) }
        case .scroll(let point):
            if let target = sync.scrolled(side, to: point) { scroll(side.other, to: target) }
        }
    }

    fileprivate func finished(_ pane: PreviewPane) {
        guard let url = pane.webView.url, url.scheme == SiteLocation.scheme, let host = url.host else { return }
        if let point = sync.loaded(pane.side, address: PreviewAddress.of(url), host: host.lowercased()) { scroll(pane.side, to: point) }
    }

    fileprivate func failed(_ pane: PreviewPane, message: String) {
        pane.isDown = true
        onEvent(PreviewEvent(side: pane.side, state: .failed, address: nil, title: nil, message: message))
    }

    fileprivate func stopped(_ pane: PreviewPane) {
        pane.isDown = true
        onEvent(PreviewEvent(side: pane.side, state: .stopped, address: nil, title: nil, message: nil))
    }
}

// passes clicks outside the sides to the views below
private final class PassThroughView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

// one side's web view, the URLs it was asked to load, and its navigation rules
@MainActor
private final class PreviewPane: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    // WebKitErrorDomain's code for a load a policy decision cancelled
    private static let policyCancelled = 102

    let side: PreviewSide
    private let configuration: WKWebViewConfiguration
    var webView: WKWebView
    weak var owner: SitePreview?
    // the URL and pick the last request loaded, the site host the side was last asked to load, the last page it started and the last committed
    var requested: URL?
    var pick = 0
    var host: String?
    var started: URL?
    var lastURL: URL?
    // whether the request shows the side, and whether its load failed or its process stopped, which the page's box then says under it
    var isVisible = false {
        didSet { webView.isHidden = !isVisible || isDown }
    }
    var isDown = false {
        didSet { webView.isHidden = !isVisible || isDown }
    }

    init(side: PreviewSide, configuration: WKWebViewConfiguration, owner: SitePreview) {
        self.side = side
        self.configuration = configuration
        self.owner = owner
        webView = Self.hiddenWebView(configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    /// A web view of the side's configuration, shown as the side is, with the pane as its delegates.
    func makeWebView() -> WKWebView {
        let webView = Self.hiddenWebView(configuration)
        webView.isHidden = !isVisible || isDown
        webView.navigationDelegate = self
        webView.uiDelegate = self
        return webView
    }

    private static func hiddenWebView(_ configuration: WKWebViewConfiguration) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: configuration)
        #if DEBUG
        webView.isInspectable = true
        #endif
        webView.isHidden = true
        return webView
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let parsed = PreviewMessage(message.body) else { return }
        owner?.received(parsed, from: self)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url, !navigationAction.shouldPerformDownload else { return decisionHandler(.cancel) }
        let target: PreviewPolicy.Target = switch navigationAction.targetFrame?.isMainFrame {
        case nil: .newWindow
        case true?: .mainFrame
        case false?: .childFrame
        }
        let allowed = decide(url, target: target, clicked: navigationAction.navigationType == .linkActivated)
        if allowed, target == .mainFrame { started = url }
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url { _ = decide(url, target: .newWindow, clicked: navigationAction.navigationType == .linkActivated) }
        return nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        lastURL = webView.url
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        owner?.finished(self)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        owner?.stopped(self)
    }

    // whether to allow a navigation; a link opened in the default browser or in this side is cancelled here
    private func decide(_ url: URL, target: PreviewPolicy.Target, clicked: Bool) -> Bool {
        switch PreviewPolicy.decide(url, target: target, clicked: clicked, host: host) {
        case .allow: return true
        case .cancel: return false
        case .openExternally:
            NSWorkspace.shared.open(url)
            return false
        case .loadInSide:
            webView.load(URLRequest(url: url))
            return false
        }
    }

    private func fail(_ error: any Error) {
        let error = error as NSError
        let cancelled = (error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled)
            || (error.domain == "WebKitErrorDomain" && error.code == Self.policyCancelled)
        if !cancelled { owner?.failed(self, message: error.localizedDescription) }
    }
}

// holds a message handler weakly, since the content controller keeps its handlers
@MainActor
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

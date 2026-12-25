import AppKit
import GitCore
import WebKit

/// What a preview side reached, as the page's `preview` event carries it.
enum PreviewState: String {
    case loading, loaded, failed, stopped
}

/// A preview side's state for the page, with the address, title and served file it loaded or the failure's message.
struct PreviewEvent: Equatable {
    let side: PreviewSide
    let state: PreviewState
    let address: String?
    let title: String?
    let message: String?
    /// The repository path of the file served for the loaded page, nil when none was.
    var file: String? = nil
    /// Whether the loaded page's server updates it as files change.
    var updatesItself = false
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
    private let onMark: @MainActor (PreviewSide, PreviewMessage) -> Void
    private let pictures: PictureSchemeHandler
    private var handler: SiteSchemeHandler?
    private var panes: [PreviewSide: PreviewPane] = [:]
    private var marks: [PreviewSide: SideMarks] = [.before: SideMarks(), .after: SideMarks()]
    private var sync = PreviewSync()
    // the sides the latest request gave a frame
    private var framed: Set<PreviewSide> = []
    private var scriptFailure: String?
    private var isClosed = false

    /// Builds the preview of a page; `onEvent` gets the sides' states, and `onMark` what the user marks on a side and the pins it finds.
    init(
        client: GitClient, pictures: PictureSchemeHandler, page: WKWebView, onEvent: @escaping @MainActor (PreviewEvent) -> Void,
        onMark: @escaping @MainActor (PreviewSide, PreviewMessage) -> Void
    ) {
        self.client = client
        self.pictures = pictures
        self.page = page
        self.onEvent = onEvent
        self.onMark = onMark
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
                    pane.site = nil
                    pane.webView.load(URLRequest(url: Self.blank))
                }
                continue
            }
            let rectangle = PreviewGeometry.rectangle(of: frame, pageZoom: pageZoom)
            pane.webView.frame = rectangle
            pane.webView.pageZoom = PreviewGeometry.zoom(width: rectangle.width, siteWidth: request.siteWidth)
            let appears = frame.visible && !pane.isVisible
            pane.isVisible = frame.visible
            guard frame.url != pane.requested || request.pick != pane.pick else {
                // the page shows a side once its picture is kept, which may be after the side loaded its address
                if appears, case .pictures? = pane.site, !pane.hasPicture { load(pane.started ?? frame.url, in: pane) }
                continue
            }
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
                if pane.site?.isLed(by: site(beside: side)) == true { continue }
                let list = webView.backForwardList
                guard let item = command == .back ? list.backItem : list.forwardItem, let site = pane.site?.returning(to: item.url) else { continue }
                // the side's site is that of the URL it's asked to load, before the load starts
                pane.site = site
                pane.isDown = false
                pane.isLoadingPage = true
                pane.isAwaited = true
                sync.requested(side, address: PreviewAddress.of(item.url))
                webView.go(to: item)
                onEvent(PreviewEvent(side: side, state: .loading, address: PreviewAddress.of(item.url), title: nil, message: nil))
            case .reload:
                // a kept picture stays as it was taken
                if pane.hasPicture, !pane.isDown { continue }
                let reloaded = PreviewReload.url(
                    loading: webView.isLoading, down: pane.isDown, posted: pane.isPosted, started: pane.started, committed: pane.lastURL,
                    requested: pane.requested
                )
                if let url = reloaded {
                    load(url, in: pane)
                } else if let url = webView.url {
                    pane.isDown = false
                    pane.isLoadingPage = true
                    pane.isAwaited = true
                    webView.reload()
                    onEvent(PreviewEvent(side: side, state: .loading, address: PreviewAddress.of(url), title: nil, message: nil))
                }
            }
        }
    }

    /// Turns pin mode on in the framed sides whose pages take pins, or off in both.
    func setPinMode(_ on: Bool) {
        for side in PreviewSide.allCases {
            marks[side]?.pinMode = on && framed.contains(side)
            sendPinMode(side)
        }
    }

    /// Keeps a side's pins and shows them; the pin to reveal is scrolled to once the side's page has loaded.
    func setPins(_ request: PreviewPinsRequest) {
        marks[request.side]?.pins = request.pins
        marks[request.side]?.reveal = request.reveal
        sendPins(request.side)
        if panes[request.side]?.isLoadingPage == false { sendReveal(request.side) }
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
        self.handler = handler
        for side in PreviewSide.allCases {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = store
            configuration.setURLSchemeHandler(handler, forURLScheme: SiteLocation.scheme)
            configuration.setURLSchemeHandler(pictures, forURLScheme: PreviewSite.pictureScheme)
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
        pane.site = PreviewSite(url)
        pane.started = url
        pane.hasPicture = false
        pane.isDown = false
        pane.isLoadingPage = true
        pane.isAwaited = true
        sync.requested(pane.side, address: address)
        pane.webView.load(URLRequest(url: url))
        onEvent(PreviewEvent(side: pane.side, state: .loading, address: address, title: nil, message: nil))
    }

    private func scroll(_ side: PreviewSide, to point: CGPoint) {
        call("scrollTo(x, y)", ["x": Double(point.x), "y": Double(point.y)], in: side)
    }

    // the site of the other side, while it's framed
    private func site(beside side: PreviewSide) -> PreviewSite? {
        framed.contains(side.other) ? panes[side.other]?.site : nil
    }

    private func takesPins(_ side: PreviewSide) -> Bool {
        panes[side]?.site?.takesPins == true
    }

    private func sendPinMode(_ side: PreviewSide) {
        call("setPinMode(on)", ["on": marks[side]?.pinMode == true && takesPins(side)], in: side)
    }

    private func sendPins(_ side: PreviewSide) {
        guard takesPins(side) else { return }
        call("showPins(pins)", ["pins": (marks[side]?.pins ?? []).map(Self.argument)], in: side)
    }

    // a pin is revealed once, on the page loaded when it was asked for or on the next
    private func sendReveal(_ side: PreviewSide) {
        guard let key = marks[side]?.reveal else { return }
        marks[side]?.reveal = nil
        call("revealPin(key)", ["key": key], in: side)
    }

    // calls a function of the side's script, which a page that hasn't run it yet lacks
    private func call(_ function: String, _ arguments: [String: Any], in side: PreviewSide) {
        panes[side]?.webView.callAsyncJavaScript(
            "globalThis.heresPreview?.\(function)", arguments: arguments, in: nil, in: Self.world, completionHandler: nil
        )
    }

    private static func argument(_ pin: PreviewPin) -> [String: Any] {
        var object: [String: Any] = ["key": pin.key ?? NSNull(), "number": pin.number ?? NSNull(), "current": pin.current]
        if let quote = pin.quote { object["quote"] = quote }
        if let element = pin.element { object["element"] = ["path": element.path, "html": element.html] }
        return object
    }

    fileprivate func received(_ message: PreviewMessage, from pane: PreviewPane) {
        let side = pane.side
        switch message {
        case .location(let address, let title, let updatesItself):
            let file = handler?.served.file(committed: pane.lastURL, shown: pane.webView.url)
            onEvent(PreviewEvent(side: side, state: .loaded, address: address, title: title, message: nil, file: file, updatesItself: updatesItself))
            let other = site(beside: side)
            let followed = sync.reported(side, address: address) { address in
                pane.site.flatMap { other?.address(following: $0, to: address) }
            }
            if let followed, let other, let url = URL(string: other.origin + followed), let pane = panes[side.other] { load(url, in: pane) }
            // a same-document navigation finishes without didFinish
            if !pane.webView.isLoading { finished(pane) }
        case .scroll(let point):
            if let target = sync.scrolled(side, to: point) { scroll(side.other, to: target) }
        case .pin, .pinModeEnded:
            setPinMode(false)
            onMark(side, message)
        case .selection, .pins, .pinClicked:
            onMark(side, message)
        }
    }

    fileprivate func finished(_ pane: PreviewPane) {
        guard let url = pane.webView.url, let site = PreviewSite(url), pane.site?.returning(to: url) != nil else { return }
        pane.isLoadingPage = false
        if let point = sync.loaded(pane.side, address: PreviewAddress.of(url), host: site.origin) { scroll(pane.side, to: point) }
        sendPinMode(pane.side)
        sendPins(pane.side)
        sendReveal(pane.side)
    }

    // a server's page tells each load, a clicked link's too, so what the server writes while it answers doesn't reload it
    fileprivate func committed(_ pane: PreviewPane) {
        pane.hasPicture = pane.webView.url.map(pictures.hasPicture(at:)) ?? false
        guard let url = pane.webView.url, case .server? = pane.site, pane.site?.holds(url) == true else { return }
        onEvent(PreviewEvent(side: pane.side, state: .loading, address: PreviewAddress.of(url), title: nil, message: nil))
    }

    fileprivate func failed(_ pane: PreviewPane, message: String) {
        pane.isLoadingPage = false
        pane.isDown = true
        onEvent(PreviewEvent(side: pane.side, state: .failed, address: nil, title: nil, message: message))
    }

    fileprivate func stopped(_ pane: PreviewPane) {
        pane.isLoadingPage = false
        pane.isDown = true
        onEvent(PreviewEvent(side: pane.side, state: .stopped, address: nil, title: nil, message: nil))
    }
}

extension PreviewPolicy.Target {
    @MainActor init(_ action: WKNavigationAction) {
        self = switch action.targetFrame?.isMainFrame {
        case nil: .newWindow
        case true?: .mainFrame
        case false?: .childFrame
        }
    }
}

// a side's pin mode, pins, and the key of a pin to reveal once its page has loaded
private struct SideMarks {
    var pinMode = false
    var pins: [PreviewPin] = []
    var reveal: Int?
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
    // the URL and pick the last request loaded, the site the side was last asked to load, the last page it started and the last committed
    var requested: URL?
    var pick = 0
    var site: PreviewSite?
    var started: URL?
    var lastURL: URL?
    // whether a navigation started and hasn't finished, failed or stopped
    var isLoadingPage = false
    // whether a load asked for by the page, told as loading, hasn't reached a page or failed yet
    var isAwaited = false
    // whether the page answered a form, and whether the navigation last allowed sends one
    private(set) var isPosted = false
    private var isPosting = false
    // whether the request shows the side, and whether its load failed or its process stopped, which the page's box then says under it
    var isVisible = false {
        didSet { webView.isHidden = !isVisible || isDown }
    }
    var isDown = false {
        didSet { webView.isHidden = !isVisible || isDown }
    }
    // whether the page the side shows is a kept picture, false while it loads
    var hasPicture = false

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
        let target = PreviewPolicy.Target(navigationAction)
        let allowed = decide(url, target: target, clicked: navigationAction.navigationType == .linkActivated)
        if allowed, target == .mainFrame {
            started = url
            hasPicture = false
            isLoadingPage = true
            isPosting = navigationAction.request.httpMethod == "POST"
        }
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

    func webView(
        _ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let trust = challenge.protectionSpace.serverTrust, site?.acceptsCertificate(of: challenge.protectionSpace.host) == true else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        lastURL = webView.url
        isAwaited = false
        isPosted = isPosting
        owner?.committed(self)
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
        switch PreviewPolicy.decide(url, target: target, clicked: clicked, site: site) {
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
        let refused = error.domain == "WebKitErrorDomain" && error.code == Self.policyCancelled
        if refused, isAwaited, case .server? = site {
            isAwaited = false
            owner?.failed(self, message: "This address leads to a file or to another site, which the preview doesn't show.")
        } else if !refused, !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled) {
            isAwaited = false
            owner?.failed(self, message: error.localizedDescription)
        }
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

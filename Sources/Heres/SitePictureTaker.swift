import AppKit
import GitCore
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// A page's picture as taken: the address it ended at, without a fragment, a JPEG for each width, and the widths cut at the longest height.
struct TakenPicture: Sendable, Equatable {
    let address: String
    let images: [Int: Data]
    let cut: [Int]
}

extension PictureFailure {
    static let notHeld = PictureFailure(code: "pictureGone", message: "The page's picture is gone: Heres holds only the last one it took.")

    static func notTaken(_ reason: String) -> PictureFailure {
        PictureFailure(code: "pictureFailed", message: reason)
    }
}

/// A part of a page's picture, in CSS px: the position the window scrolls to, and the part's top and height on the page.
struct PictureTile: Equatable {
    let scroll: Int, top: Int, height: Int
}

/// How a page is laid out for its picture, and the picture's size in pixels.
enum PictureLayout {
    /// The longest part of a page in its picture, in CSS px.
    static let longest = 16_000
    private static let phoneWidth = 390

    /// The size in CSS px of the window a page of a width is laid out in.
    static func window(width: Int) -> (width: Int, height: Int) {
        (width, width == phoneWidth ? 844 : 800)
    }

    /// The parts that cover a page from its top, one window each and the last one cut to what remains.
    static func tiles(pageHeight: Int, windowHeight: Int) -> [PictureTile] {
        let page = max(pageHeight, windowHeight), height = min(page, longest)
        return stride(from: 0, to: height, by: windowHeight).map { top in
            PictureTile(scroll: min(top, page - windowHeight), top: top, height: min(windowHeight, height - top))
        }
    }

    static func isCut(pageHeight: Int) -> Bool {
        pageHeight > longest
    }

    /// The pixels per CSS px of a width's picture: a phone's is drawn at twice its size.
    static func scale(width: Int) -> Int {
        width == phoneWidth ? 2 : 1
    }
}

/// How long a take waits for the worktree's files to be still, so the site's server has the new ones.
enum StillFiles {
    static let quiet = Duration.seconds(2), longest = Duration.seconds(10)

    /// The time left at `now` of a wait begun at `start`, nil once the files have been still for 2 seconds or the wait has lasted 10.
    static func wait(at now: ContinuousClock.Instant, since start: ContinuousClock.Instant, lastChange: ContinuousClock.Instant?) -> Duration? {
        guard let lastChange else { return nil }
        let end = min(lastChange + quiet, start + longest)
        return end > now ? now.duration(to: end) : nil
    }
}

/// The last picture a page's bridge took, until it's kept.
struct PictureHold {
    struct Held: Sendable, Equatable {
        let version: CommitHash
        let takenAt: Date
        let picture: TakenPicture
    }

    private var held: (id: String, picture: Held)?

    /// Holds a picture in place of the one before, and returns its id.
    mutating func hold(_ picture: Held) -> String {
        let id = UUID().uuidString
        held = (id, picture)
        return id
    }

    /// The picture with an id, which is no longer held; nil when another one or none is.
    mutating func take(_ id: String) -> Held? {
        guard let held, held.id == id else { return nil }
        self.held = nil
        return held.picture
    }

    mutating func drop() {
        held = nil
    }
}

/// Gives one take at a time its turn, in the order they asked.
@MainActor
final class PictureTurns {
    private var isTaken = false
    private var waiting: [(id: UUID, turn: CheckedContinuation<Bool, Never>)] = []

    /// Waits for a turn, which `end` ends; false when the task was cancelled before it came.
    func wait() async -> Bool {
        guard !Task.isCancelled else { return false }
        guard isTaken else {
            isTaken = true
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { turn in
                if Task.isCancelled { turn.resume(returning: false) } else { waiting.append((id, turn)) }
            }
        } onCancel: {
            Task { @MainActor in self.leave(id) }
        }
    }

    func end() {
        if waiting.isEmpty { isTaken = false } else { waiting.removeFirst().turn.resume(returning: true) }
    }

    private func leave(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).turn.resume(returning: false)
    }
}

/// Takes pictures of a local server's pages in a web view outside any window, one page at a time for all windows.
@MainActor
final class SitePictureTaker {
    private let script: URL
    private let turns = PictureTurns()

    init(script: URL = Bundle.main.resourceURL!.appendingPathComponent("web/js/picture-agent.js")) {
        self.script = script
    }

    /// Takes a page at each width; nil when the server has no such page. Cancelling the task ends the take.
    func take(_ address: String, from origin: ServerOrigin) async throws(PictureFailure) -> TakenPicture? {
        let cancelled = PictureFailure.notTaken("The window was closed.")
        guard await turns.wait() else { throw cancelled }
        defer { turns.end() }
        // App Nap would stop the page's work while Heres is behind other apps
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Taking a picture of a website's page")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let source: String
        do {
            source = try String(contentsOf: script, encoding: .utf8)
        } catch {
            throw .notTaken("The script for pictures couldn't be read: \(error.localizedDescription)")
        }
        let page = PicturedPage(origin: origin, script: source)
        defer { page.close() }
        let result: Result<TakenPicture?, PictureFailure> = await withTaskCancellationHandler {
            do throws(PictureFailure) {
                return .success(try await page.take(address))
            } catch {
                return .failure(error)
            }
        } onCancel: {
            Task { @MainActor in page.stop(cancelled) }
        }
        return try result.get()
    }
}

// one page in its own web view, which stores nothing, loaded once and taken at each width
@MainActor
private final class PicturedPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    private enum Interruption: Error {
        // the page went to another address or loaded again, so what was taken of it is dropped
        case loadedAgain
        case failed(PictureFailure)
    }

    private static let loadLimit = Duration.seconds(30), answerLimit = Duration.seconds(10), settleLimit = Duration.seconds(10)
    private static let pollInterval = Duration.milliseconds(50)
    private static let mostLoads = 3
    // WebKitErrorDomain's code for a load a policy decision cancelled
    private static let policyCancelled = 102
    nonisolated private static let quality = 0.8
    private static let otherSite = PictureFailure.notTaken("This address leads to a file or to another site, which Heres takes no picture of.")

    private let origin: ServerOrigin
    private let webView: WKWebView
    private var failure: PictureFailure?
    // the navigations started, the one whose page is taken, and whether the last one hasn't finished or found no page
    private var loads = 0
    private var takenLoad = 0
    private var isLoading = false
    private var isMissing = false
    private var onLoad: (@MainActor () -> Void)?
    // the wait running, which a failure ends
    private var waits = 0
    private var stopWaiting: (@MainActor (PictureFailure) -> Void)?

    init(origin: ServerOrigin, script: String) {
        self.origin = origin
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .none
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        webView = WKWebView(frame: Self.frame(width: SitePictures.widths[0]), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func take(_ address: String) async throws(PictureFailure) -> TakenPicture? {
        guard let url = URL(string: origin.description + address) else { throw .notTaken("This address can't be loaded.") }
        isLoading = true
        webView.load(URLRequest(url: url))
        for _ in 0..<Self.mostLoads {
            do throws(Interruption) {
                try await loaded()
                return isMissing ? nil : try await pictures()
            } catch {
                if case .failed(let failure) = error { throw failure }
            }
        }
        throw .notTaken("The page kept loading again.")
    }

    /// Ends the take with a failure, also while the page doesn't answer.
    func stop(_ failure: PictureFailure) {
        if self.failure == nil { self.failure = failure }
        stopWaiting?(failure)
    }

    func close() {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    private static func frame(width: Int) -> CGRect {
        let window = PictureLayout.window(width: width)
        return CGRect(x: 0, y: 0, width: window.width, height: window.height)
    }

    private func pictures() async throws(Interruption) -> TakenPicture {
        takenLoad = loads
        var images: [Int: Data] = [:], cut: [Int] = [], address = "/"
        for (index, width) in SitePictures.widths.enumerated() {
            if index > 0 { _ = try await run("restore()") }
            webView.frame = Self.frame(width: width)
            try await settle(width: width)
            // the address the page ended at, after its own redirects too
            if index == 0, let url = webView.url { address = String(PreviewAddress.of(url).prefix { $0 != "#" }) }
            let pageHeight = Int(try await run("measure()"))
            images[width] = try await image(width: width, pageHeight: pageHeight)
            if PictureLayout.isCut(pageHeight: pageHeight) { cut.append(width) }
        }
        return TakenPicture(address: address, images: images, cut: cut)
    }

    private func loaded() async throws(Interruption) {
        let load: Result<Void, PictureFailure> = await answer(within: Self.loadLimit, else: "The page took over 30 seconds to load.") { end in
            if isLoading { onLoad = { end(.success(())) } } else { end(.success(())) }
        }
        if case .failure(let failure) = load { throw .failed(failure) }
    }

    // a page that keeps changing is taken as it is after a while
    private func settle(width: Int) async throws(Interruption) {
        _ = try await run("begin()")
        let end = ContinuousClock.now + Self.settleLimit
        while try await run("settled(\(width))") != 1, ContinuousClock.now < end {
            // a cancelled sleep returns at once, and the next call throws the take's failure
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    private func image(width: Int, pageHeight: Int) async throws(Interruption) -> Data {
        let window = PictureLayout.window(width: width), scale = PictureLayout.scale(width: width)
        let tiles = PictureLayout.tiles(pageHeight: pageHeight, windowHeight: window.height)
        let height = (tiles.last.map { $0.top + $0.height } ?? 0) * scale
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width * scale, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw .failed(.notTaken("The picture couldn't be drawn.")) }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width * scale, height: height))
        for tile in tiles {
            var scrolled = 0
            if tile.top > 0 {
                _ = try await run("moveTo(\(tile.scroll))")
                scrolled = Int(try await run("clear()"))
            }
            let shown = try await snapshot()
            // the context's y starts at the bottom, the page's at the top
            func rectangle(top: Int, height part: Int) -> CGRect {
                CGRect(x: 0, y: height - (top + part) * scale, width: width * scale, height: part * scale)
            }
            context.saveGState()
            context.clip(to: rectangle(top: tile.top, height: tile.height))
            context.draw(shown, in: rectangle(top: scrolled, height: window.height))
            context.restoreGState()
        }
        guard let drawn = context.makeImage(), let data = await Self.jpeg(drawn) else {
            throw .failed(.notTaken("The picture couldn't be encoded."))
        }
        return data
    }

    @concurrent private static func jpeg(_ image: CGImage) async -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private func snapshot() async throws(Interruption) -> CGImage {
        try await ask { end in
            webView.takeSnapshot(with: WKSnapshotConfiguration()) { image, error in
                if let image = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    end(.success(image))
                } else {
                    end(.failure(.notTaken("The snapshot failed: \(error?.localizedDescription ?? "it has no image")")))
                }
            }
        }
    }

    // calls a function of the page's script; one that returns nothing gives 0
    private func run(_ function: String) async throws(Interruption) -> Double {
        try await ask { end in
            webView.callAsyncJavaScript("return Number(heresPictures.\(function) ?? 0)", arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value as NSNumber) where value.doubleValue.isFinite: end(.success(value.doubleValue))
                case .success: end(.failure(.notTaken("The page couldn't be readied for its picture.")))
                case .failure(let error): end(.failure(.notTaken("The page couldn't be readied for its picture: \(error.localizedDescription)")))
                }
            }
        }
    }

    // the page's answer, unless it loaded again since its pictures began
    private func ask<T: Sendable>(_ start: (@escaping @MainActor (Result<T, PictureFailure>) -> Void) -> Void) async throws(Interruption) -> T {
        let result = await answer(within: Self.answerLimit, else: "The page stopped answering.", start)
        if let failure { throw .failed(failure) }
        guard takenLoad == loads else { throw .loadedAgain }
        switch result {
        case .success(let value): return value
        case .failure(let failure): throw .failed(failure)
        }
    }

    // waits for what `start` begins, until the limit or a failure
    private func answer<T: Sendable>(
        within limit: Duration, else reason: String, _ start: (@escaping @MainActor (Result<T, PictureFailure>) -> Void) -> Void
    ) async -> Result<T, PictureFailure> {
        if let failure { return .failure(failure) }
        waits += 1
        let wait = waits
        let timer = Task {
            do { try await Task.sleep(for: limit) } catch { return }
            if wait == waits { stop(.notTaken(reason)) }
        }
        defer { timer.cancel() }
        return await withCheckedContinuation { continuation in
            let end: @MainActor (Result<T, PictureFailure>) -> Void = { result in
                guard wait == self.waits, self.stopWaiting != nil else { return }
                self.stopWaiting = nil
                continuation.resume(returning: result)
            }
            stopWaiting = { end(.failure($0)) }
            start(end)
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let target = PreviewPolicy.Target(navigationAction)
        guard let url = navigationAction.request.url, !navigationAction.shouldPerformDownload,
              PreviewPolicy.decide(url, target: target, clicked: false, site: .server(origin)) == .allow
        else {
            decisionHandler(.cancel)
            if target == .mainFrame { stop(Self.otherSite) }
            return
        }
        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let status = (navigationResponse.response as? HTTPURLResponse)?.statusCode
        if navigationResponse.isForMainFrame, status == 404 || status == 410 {
            decisionHandler(.cancel)
            isMissing = true
            endLoad()
            return
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType { stop(Self.otherSite) }
    }

    func webView(
        _ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let trust = challenge.protectionSpace.serverTrust, PreviewSite.server(origin).acceptsCertificate(of: challenge.protectionSpace.host) else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loads += 1
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endLoad()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        stop(.notTaken("The page stopped working."))
    }

    // no window opens for a page out of sight; without a method that shows its dialogs, WebKit answers them itself
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    func webView(
        _ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        .deny
    }

    private func endLoad() {
        isLoading = false
        onLoad?()
        onLoad = nil
    }

    // a load cancelled here or by the page's next one ends otherwise
    private func fail(_ error: any Error) {
        let error = error as NSError
        guard !(error.domain == "WebKitErrorDomain" && error.code == Self.policyCancelled),
              !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled)
        else { return }
        stop(.notTaken(error.localizedDescription))
    }
}

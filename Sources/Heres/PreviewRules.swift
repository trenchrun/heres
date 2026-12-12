import Foundation
import GitCore

/// A `heres-site://` response: its status, headers and body.
struct SiteResponse: Equatable {
    let status: Int
    let headers: [String: String]
    let body: Data
}

extension SiteResponse {
    /// The methods the scheme answers with content.
    static let methods: Set = ["GET", "HEAD"]

    /// The response to an address's read and method; `result` is nil when the host was refused.
    static func make(_ result: Result<SiteFile, GitError>?, address: String, method: String) -> SiteResponse {
        guard methods.contains(method) else { return SiteResponse(status: 405, headers: ["Content-Length": "0"], body: Data()) }
        let (status, type, body) = content(result, address: address)
        return SiteResponse(status: status, headers: ["Content-Type": type, "Content-Length": String(body.count)], body: method == "HEAD" ? Data() : body)
    }

    private static let html = "text/html; charset=utf-8", plain = "text/plain; charset=utf-8"

    private static func content(_ result: Result<SiteFile, GitError>?, address: String) -> (Int, String, Data) {
        switch result {
        case nil:
            return (400, plain, Data("This address's host isn't a version of a site Heres serves.".utf8))
        case .success(.file(let path, let bytes)):
            return (200, GitClient.siteContentType(of: path, content: bytes), bytes)
        case .success(.redirect(let target)):
            let target = escaped(target)
            let refresh = "<meta http-equiv=\"refresh\" content=\"0; url=\(target)\">"
            return (200, html, page(title: "Moved", head: refresh, body: "<a href=\"\(target)\">\(target)</a>"))
        case .success(.notFound(let page?)):
            return (404, GitClient.siteContentType(of: "404.html", content: page), page)
        case .success(.notFound(nil)):
            let shown = escaped(address.removingPercentEncoding ?? address)
            return (404, html, page(title: "Not found", head: "", body: "<p>\(shown) isn't in this version of the site.</p>"))
        case .success(.tooLarge):
            return (413, plain, Data("This file is over 16 MiB.".utf8))
        case .failure(let error):
            let message = if case .failure(_, let text) = BridgeReply(error) { text } else { "\(error)" }
            if case .contentsNotDownloaded = error { return (503, plain, Data(message.utf8)) }
            return (500, plain, Data(message.utf8))
        }
    }

    private static func page(title: String, head: String, body: String) -> Data {
        Data("<!doctype html><html><head><meta charset=\"utf-8\">\(head)<title>\(title)</title></head><body>\(body)</body></html>".utf8)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }
}

/// The scheme tasks started and not yet answered or stopped.
struct TaskLedger {
    private var running: Set<ObjectIdentifier> = []

    mutating func start(_ id: ObjectIdentifier) {
        running.insert(id)
    }

    mutating func stop(_ id: ObjectIdentifier) {
        running.remove(id)
    }

    /// Whether a task may be answered now, which it can't be again.
    mutating func finish(_ id: ObjectIdentifier) -> Bool {
        running.remove(id) != nil
    }
}

/// Where the preview's sides sit over the page and the zoom that lays their pages out at the site width.
enum PreviewGeometry {
    /// A frame's rectangle in points from the page's top left.
    static func rectangle(of frame: PreviewFrame, pageZoom: Double) -> CGRect {
        CGRect(x: frame.x * pageZoom, y: frame.y * pageZoom, width: frame.width * pageZoom, height: frame.height * pageZoom)
    }

    /// The page zoom of a side `width` points wide whose page is `siteWidth` CSS px wide.
    static func zoom(width: Double, siteWidth: Double) -> Double {
        width / siteWidth
    }
}

/// Which navigations a preview side allows, opens in the default browser, loads in the side in place of a new window, or cancels.
enum PreviewPolicy {
    enum Target {
        case mainFrame, newWindow, childFrame
    }

    enum Decision {
        case allow, cancel, openExternally, loadInSide
    }

    private static let childFrameSchemes: Set = ["http", "https", "data", "blob"], emptyPages: Set = ["about:blank", "about:srcdoc"]

    /// The decision for a navigation to `url`; `host` is the site host the side was last asked to load.
    static func decide(_ url: URL, target: Target, clicked: Bool, host: String?) -> Decision {
        let scheme = url.scheme?.lowercased() ?? ""
        let blank = url.absoluteString == "about:blank"
        let ownSite = scheme == SiteLocation.scheme && host != nil && url.host?.lowercased() == host
        switch target {
        case .mainFrame where ownSite || blank:
            return .allow
        case .newWindow where clicked && ownSite:
            return .loadInSide
        case .mainFrame, .newWindow:
            return clicked && ["http", "https", "mailto"].contains(scheme) ? .openExternally : .cancel
        case .childFrame:
            return ownSite || emptyPages.contains(url.absoluteString) || childFrameSchemes.contains(scheme) ? .allow : .cancel
        }
    }
}

/// What Reload loads in a side.
enum PreviewReload {
    /// The URL a side loading, or down after a failed load or a stop, loads anew: the last it started, committed or was asked for; nil to reload in place.
    static func url(loading: Bool, down: Bool, started: URL?, committed: URL?, requested: URL?) -> URL? {
        guard loading || down else { return nil }
        return started ?? committed ?? requested
    }
}

/// The address of a preview URL: its path, query and fragment as encoded in the URL.
enum PreviewAddress {
    static func of(_ url: URL) -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return "/" }
        let path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        return path + (parts.percentEncodedQuery.map { "?" + $0 } ?? "") + (parts.percentEncodedFragment.map { "#" + $0 } ?? "")
    }
}

/// A message from the agent a preview page runs; anything but these shapes is ignored.
enum PreviewMessage: Equatable {
    case location(address: String, title: String?)
    case scroll(CGPoint)

    /// The most characters a location's title keeps.
    static let titleLimit = 1_024

    init?(_ body: Any) {
        guard let body = body as? [String: Any] else { return nil }
        switch body["kind"] as? String {
        case "location":
            guard let address = body["address"] as? String, address.hasPrefix("/"), address.count <= BridgeRequest.previewAddressLimit else { return nil }
            self = .location(address: address, title: (body["title"] as? String).map { String($0.prefix(Self.titleLimit)) })
        case "scroll":
            guard let x = (body["x"] as? NSNumber)?.doubleValue, let y = (body["y"] as? NSNumber)?.doubleValue, x.isFinite, y.isFinite else { return nil }
            self = .scroll(CGPoint(x: x, y: y))
        default:
            return nil
        }
    }
}

/// A folder chosen for a worktree's site, as a path relative to its top level.
enum SiteFolder {
    /// The relative path of a resolved folder in a resolved top level, `""` for the top level; refuses one outside it, naming the worktree.
    static func relative(_ folder: String, in top: String, named worktree: String) throws(GitError) -> String {
        if folder == top { return "" }
        let prefix = top.hasSuffix("/") ? top : top + "/"
        guard folder.hasPrefix(prefix) else { throw .invalidRequest(field: "folder", reason: "isn't inside \(worktree)") }
        return String(folder.dropFirst(prefix.count))
    }
}

extension PreviewSide {
    var other: PreviewSide {
        self == .before ? .after : .before
    }
}

/// Which address and scroll position each side of the preview takes from the other.
struct PreviewSync {
    private struct SideState {
        // the address the side last reported, until it's asked to load another
        var current: String?
        // the address the side was last asked to load, until it reports one
        var pending: String?
        var lastLoad: (address: String, host: String)?
        var isLoaded = false
        var position: CGPoint?
        // a scroll the other side reported while this one loaded
        var held: CGPoint?
    }

    private var states: [PreviewSide: SideState] = [.before: SideState(), .after: SideState()]

    /// A side was asked to load an address.
    mutating func requested(_ side: PreviewSide, address: String) {
        states[side]?.pending = address
        states[side]?.current = nil
        states[side]?.isLoaded = false
    }

    /// A side reported an address: the address the other side should load, or nil.
    mutating func reported(_ side: PreviewSide, address: String) -> String? {
        states[side]?.current = address
        states[side]?.pending = nil
        guard let other = states[side.other], other.current != address, other.pending != address else { return nil }
        requested(side.other, address: address)
        return address
    }

    /// A side finished loading an address: the scroll position to restore, or nil.
    mutating func loaded(_ side: PreviewSide, address: String, host: String) -> CGPoint? {
        guard var state = states[side] else { return nil }
        defer { states[side] = state }
        let last = state.lastLoad
        state.lastLoad = (address, host)
        state.isLoaded = true
        if let held = state.held {
            state.held = nil
            state.position = held
            return held
        }
        guard last?.address == address else {
            state.position = nil
            return nil
        }
        return last?.host == host ? nil : state.position
    }

    /// A side scrolled to a position in CSS px: the position the other side should scroll to now, or nil when it isn't loaded yet.
    mutating func scrolled(_ side: PreviewSide, to point: CGPoint) -> CGPoint? {
        states[side]?.position = point
        guard states[side.other]?.isLoaded == true else {
            states[side.other]?.held = point
            return nil
        }
        states[side.other]?.position = point
        return point
    }
}

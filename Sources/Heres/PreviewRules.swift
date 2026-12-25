import Foundation
import GitCore

/// A `heres-site://` or `heres-picture://` response: its status, headers and body.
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

    /// The response for a picture's page: both widths' images in one HTML page, or a page saying there's no picture.
    static func picture(_ kept: (SitePicture, [Int: Data])?, address: String) -> SiteResponse {
        let shown = escaped(address.removingPercentEncoding ?? address), title = "Picture of \(shown)"
        let body = if let (_, images) = kept {
            page(title: title, head: "<style>\(pictureStyle)</style>", body: images.sorted { $0.key > $1.key }.map { width, image in
                "<img class=\"w\(width)\" alt=\"\(title)\" src=\"data:image/jpeg;base64,\(image.base64EncodedString())\">"
            }.joined())
        } else {
            page(title: "No picture", head: "", body: "<p>Heres has no picture of \(shown) in this version.</p>")
        }
        let headers = ["Content-Type": html, "Content-Length": String(body.count), "Content-Security-Policy": picturePolicy]
        return SiteResponse(status: kept == nil ? 404 : 200, headers: headers, body: body)
    }

    private static let picturePolicy = "default-src 'none'; img-src data:; style-src 'unsafe-inline'"
    // the page's width picks the image, which fills it so its height is the page's own
    private static let pictureStyle = """
        body { margin: 0; background: #fff; } img { display: block; width: 100%; -webkit-user-drag: none; -webkit-user-select: none; }
        .w390 { display: none; } @media (max-width: 600px) { .w390 { display: block; } .w1280 { display: none; } }
        """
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

/// Which `heres-picture://` requests are answered, and the addresses a page's picture may be kept under.
enum PictureRequest {
    /// Whether a request is answered: its main document is a picture's page. A server's page can't read versions' pictures.
    static func isServed(to mainDocument: URL?) -> Bool {
        mainDocument?.scheme?.lowercased() == PreviewSite.pictureScheme
    }

    /// A URL's address without its fragment, then the page's other form, with or without the slash that ends its path.
    static func addresses(of url: URL) -> [String] {
        let address = PreviewAddress.withoutFragment(PreviewAddress.of(url)), path = String(address.prefix { $0 != "?" })
        guard path != "/" else { return [address] }
        return [address, (path.hasSuffix("/") ? String(path.dropLast()) : path + "/") + address.dropFirst(path.count)]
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

extension PreviewSite {
    /// The site a URL belongs to; nil for one that is neither a version's page or picture nor on a server on this Mac.
    init?(_ url: URL) {
        let host = url.host?.lowercased() ?? ""
        switch url.scheme?.lowercased() {
        case SiteLocation.scheme:
            guard let location = try? SiteLocation(host: host) else { return nil }
            self = .files(location)
        case PreviewSite.pictureScheme:
            guard let pictures = try? PreviewSite(pictureHost: host) else { return nil }
            self = pictures
        default:
            let text = url.absoluteString
            guard let separator = text.range(of: "://") else { return nil }
            let authority = text[separator.upperBound...].prefix { !"/?#".contains($0) }
            guard let origin = try? ServerOrigin(String(text[..<authority.endIndex])) else { return nil }
            self = .server(origin)
        }
    }

    /// Whether a URL is in this site: the same version's files or pictures, or the server's port at any address of this Mac.
    func holds(_ url: URL) -> Bool {
        switch (self, PreviewSite(url)) {
        case (.files(let own), .files(let other)?): own == other
        case (.server(let own), .server(let other)?): own.port == other.port
        case (.pictures(let own), .pictures(let other)?): own == other
        default: false
        }
    }

    /// The site of a side showing this one once it's at a page of its history: any version's files, or pictures, or this server; else nil.
    func returning(to url: URL) -> PreviewSite? {
        switch (self, PreviewSite(url)) {
        case (.files, .files(let location)?): .files(location)
        case (.pictures, .pictures(let version)?): .pictures(version)
        default: holds(url) ? self : nil
        }
    }

    /// The address a side showing this site loads once the other side, showing `other`, reports one; nil when it doesn't follow it.
    func address(following other: PreviewSite, to address: String) -> String? {
        switch (self, other) {
        case (.files, .files): address
        case (.pictures, .pictures), (.pictures, .server): PreviewAddress.withoutFragment(address)
        default: nil
        }
    }

    /// Whether a side showing this site moves only as the other side does, which Back and Forward then leave to it: pictures beside a server's page.
    func isLed(by other: PreviewSite?) -> Bool {
        if case .pictures = self, case .server? = other { true } else { false }
    }

    /// Whether this site's pages have elements to pin.
    var takesPins: Bool {
        if case .pictures = self { false } else { true }
    }

    /// Whether a side showing this site accepts a host's certificate from any issuer: a server's side does on this Mac.
    func acceptsCertificate(of host: String) -> Bool {
        guard case .server = self else { return false }
        return (try? ServerOrigin("https://" + (host.contains(":") ? "[\(host)]" : host))) != nil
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

    /// The decision for a navigation to `url`; `site` is what the side was last asked to load, nil before the first load.
    static func decide(_ url: URL, target: Target, clicked: Bool, site: PreviewSite?) -> Decision {
        let scheme = url.scheme?.lowercased() ?? ""
        let blank = url.absoluteString == "about:blank"
        let ownSite = site?.holds(url) ?? false
        // a picture's page links to nothing
        if case .pictures? = site { return target == .mainFrame && (ownSite || blank) ? .allow : .cancel }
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
    /// The URL a side loading, down, or showing a form's answer (`posted`) loads anew, which doesn't send the form again; nil to reload in place.
    static func url(loading: Bool, down: Bool, posted: Bool = false, started: URL?, committed: URL?, requested: URL?) -> URL? {
        guard loading || down else { return posted ? committed : nil }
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

    static func withoutFragment(_ address: String) -> String {
        String(address.prefix { $0 != "#" })
    }
}

/// An element a preview page reported: its tag name, its index among the document's elements of that tag, its `id` and `class`, CSS path and HTML start.
struct PreviewElement: Equatable {
    let tag: String
    let index: Int
    let id: String?
    let classes: String?
    let path: String
    let html: String
}

/// What the user marked on a preview page: its text, nil for an element without any; its rectangle in the viewport in CSS px; and its element.
struct PreviewMark: Equatable {
    let quote: String?
    let rect: CGRect
    let element: PreviewElement
}

/// A comment's pin as a preview page found it: the comment's key, nil for an editor's pending pin, and the pin's top in the document in CSS px.
struct PinReport: Equatable {
    let key: Int?
    let found: Bool
    let top: Double
}

/// A message from the agent a preview page runs; anything but these shapes, within their limits, is ignored.
enum PreviewMessage: Equatable {
    /// A page's address and title, and whether the server that built it updates it as files change.
    case location(address: String, title: String?, updatesItself: Bool = false)
    case scroll(CGPoint)
    /// The text the user selected, or nil once a reported selection is gone.
    case selection(PreviewMark?)
    case pin(PreviewMark), pins([PinReport]), pinClicked(key: Int?), pinModeEnded

    /// The most characters a location's title keeps.
    static let titleLimit = 1_024
    /// The most UTF-16 code units a mark's quote has.
    static let quoteLimit = 4_000
    /// The most UTF-16 code units an element's `id`, `class`, path and HTML each have.
    static let elementFieldLimit = 500
    /// The most pins a `pins` message reports.
    static let pinsLimit = 101
    /// The highest index of an element among those of its tag.
    static let elementIndexLimit = 1_000_000

    private struct Malformed: Error {}

    init?(_ body: Any) {
        guard let body = body as? [String: Any], let message = try? Self.parse(body) else { return nil }
        self = message
    }

    /// The fields of the page's `previewMark` event for a mark; nil for a location or a scroll.
    var markFields: [String: Any]? {
        switch self {
        case .location, .scroll: nil
        case .selection(let mark?): Self.fields(of: mark).merging(["kind": "selection"]) { $1 }
        case .selection(nil): ["kind": "selection", "quote": NSNull()]
        case .pin(let mark): Self.fields(of: mark).merging(["kind": "pin"]) { $1 }
        case .pins(let reports): ["kind": "pins", "pins": reports.map { ["key": $0.key ?? NSNull(), "found": $0.found, "top": $0.top] as [String: Any] }]
        case .pinClicked(let key): ["kind": "pinClicked", "key": key ?? NSNull()]
        case .pinModeEnded: ["kind": "pinModeEnded"]
        }
    }

    private static func fields(of mark: PreviewMark) -> [String: Any] {
        let element = mark.element
        return [
            "quote": mark.quote ?? NSNull(),
            "rect": ["x": Double(mark.rect.minX), "y": Double(mark.rect.minY), "width": Double(mark.rect.width), "height": Double(mark.rect.height)],
            "element": [
                "tag": element.tag, "index": element.index, "id": element.id ?? NSNull(), "classes": element.classes ?? NSNull(), "path": element.path,
                "html": element.html,
            ] as [String: Any],
        ]
    }

    private static func parse(_ body: [String: Any]) throws(Malformed) -> PreviewMessage {
        switch body["kind"] as? String {
        case "location":
            guard let address = body["address"] as? String, address.hasPrefix("/"), address.count <= BridgeRequest.previewAddressLimit else {
                throw Malformed()
            }
            let title = (body["title"] as? String).map { String($0.prefix(Self.titleLimit)) }
            return .location(address: address, title: title, updatesItself: body["updatesItself"] as? Bool ?? false)
        case "scroll":
            return .scroll(CGPoint(x: try finite(body["x"]), y: try finite(body["y"])))
        case "selection":
            guard !isNull(body["quote"]) else { return .selection(nil) }
            return .selection(try mark(body, quote: try text(body["quote"], limit: quoteLimit)))
        case "pin":
            return .pin(try mark(body, quote: isNull(body["quote"]) ? nil : try text(body["quote"], limit: quoteLimit)))
        case "pins":
            guard let items = body["pins"] as? [Any], items.count <= pinsLimit else { throw Malformed() }
            return .pins(try items.map { (item) throws(Malformed) in
                guard let item = item as? [String: Any], let found = item["found"] as? Bool else { throw Malformed() }
                return PinReport(key: try key(item["key"]), found: found, top: try finite(item["top"]))
            })
        case "pinClicked":
            return .pinClicked(key: try key(body["key"]))
        case "pinModeEnded":
            return .pinModeEnded
        default:
            throw Malformed()
        }
    }

    private static func mark(_ body: [String: Any], quote: String?) throws(Malformed) -> PreviewMark {
        guard let rect = body["rect"] as? [String: Any], let element = body["element"] as? [String: Any] else { throw Malformed() }
        let width = try finite(rect["width"]), height = try finite(rect["height"])
        guard width >= 0, height >= 0 else { throw Malformed() }
        let tag = try text(element["tag"], limit: 64)
        guard let first = tag.unicodeScalars.first, ("a"..."z").contains(first),
              tag.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" })
        else { throw Malformed() }
        let index = try finite(element["index"])
        guard let index = Int(exactly: index), (0...elementIndexLimit).contains(index) else { throw Malformed() }
        let path = try text(element["path"], limit: elementFieldLimit)
        guard !path.isEmpty else { throw Malformed() }
        let described = PreviewElement(
            tag: tag, index: index, id: isNull(element["id"]) ? nil : try text(element["id"], limit: elementFieldLimit),
            classes: isNull(element["classes"]) ? nil : try text(element["classes"], limit: elementFieldLimit), path: path,
            html: try text(element["html"], limit: elementFieldLimit)
        )
        return PreviewMark(quote: quote, rect: CGRect(x: try finite(rect["x"]), y: try finite(rect["y"]), width: width, height: height), element: described)
    }

    private static func key(_ value: Any?) throws(Malformed) -> Int? {
        if isNull(value) { return nil }
        guard let key = Int(exactly: try finite(value)), (1...Int(Int32.max)).contains(key) else { throw Malformed() }
        return key
    }

    private static func text(_ value: Any?, limit: Int) throws(Malformed) -> String {
        guard let text = value as? String, text.utf16.count <= limit else { throw Malformed() }
        return text
    }

    private static func finite(_ value: Any?) throws(Malformed) -> Double {
        guard let number = (value as? NSNumber)?.doubleValue, number.isFinite else { throw Malformed() }
        return number
    }

    private static func isNull(_ value: Any?) -> Bool {
        value == nil || value is NSNull
    }
}

/// The repository file served for each recent address of the preview's sites, newest 64 kept.
struct ServedFiles {
    /// How many addresses are kept.
    static let limit = 64
    // oldest first
    private var entries: [(key: String, file: String?)] = []

    /// Records the file served for a URL, nil when it served none.
    mutating func record(_ url: URL, file: String?) {
        let key = Self.key(url)
        entries.removeAll { $0.key == key }
        entries.append((key, file))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    /// The file last served for a URL's host, path and query; nil when none was or it's no longer kept.
    func file(for url: URL) -> String? {
        let key = Self.key(url)
        return entries.last { $0.key == key }?.file
    }

    /// The repository path of what a site served: a file's path, or the site folder's 404.html for a missing page it served.
    static func path(of served: SiteFile, root: RepoPath?) -> String? {
        switch served {
        case .file(let path, _): path
        case .notFound(page: _?): root.map { $0.value + "/404.html" } ?? "404.html"
        case .notFound(page: nil), .redirect, .tooLarge: nil
        }
    }

    /// The file of a side's document: the one served for its last committed load, whose URL a same-document navigation changes without a load.
    func file(committed: URL?, shown: URL?) -> String? {
        (committed ?? shown).flatMap { file(for: $0) }
    }

    /// Whether a request is for a main page: its URL is its main document's, fragments aside, or it names no main document.
    static func isPage(_ url: URL, mainDocument: URL?) -> Bool {
        mainDocument.map { key($0) == key(url) } ?? true
    }

    /// Whether a request is answered: its main document is a site's page, or it names none. A server's page can't read versions' files.
    static func serves(mainDocument: URL?) -> Bool {
        mainDocument.map { $0.scheme?.lowercased() == SiteLocation.scheme } ?? true
    }

    private static func key(_ url: URL) -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        let path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        return (parts.host?.lowercased() ?? "") + path + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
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

    /// A side reported an address: the one the other side should load, or nil; `follow` gives the one it follows to, nil when it doesn't.
    mutating func reported(_ side: PreviewSide, address: String, follow: (String) -> String? = { $0 }) -> String? {
        states[side]?.current = address
        states[side]?.pending = nil
        guard let address = follow(address), let other = states[side.other], other.current != address, other.pending != address else { return nil }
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

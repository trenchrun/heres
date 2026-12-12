import Foundation

/// A version a website preview serves: a commit, or the working tree at a reload's generation.
public enum SiteVersion: Sendable, Hashable {
    case commit(CommitHash), workingTree(generation: Int)
}

/// A version's site: the version and the folder holding it, nil for the top level; its host names both.
/// The host is `<version>.r<folder>`: a full commit hash or `w<generation>`, then the folder's UTF-8 bytes in lowercase hex.
public struct SiteLocation: Sendable, Hashable {
    public static let scheme = "heres-site"
    private static let hexDigits = Array("0123456789abcdef".utf8)

    public let version: SiteVersion
    public let root: RepoPath?

    public init(version: SiteVersion, root: RepoPath?) {
        self.version = version
        self.root = root
    }

    /// Parses a host; throws `invalidRequest` naming `url` for anything but the format above.
    public init(host: String) throws(GitError) {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].hasPrefix("r") else { throw Self.malformed }
        version = try Self.version(parts[0])
        let hex = Array(parts[1].utf8.dropFirst())
        guard !hex.isEmpty else {
            root = nil
            return
        }
        guard hex.count.isMultiple(of: 2), hex.allSatisfy(Self.hexDigits.contains) else { throw Self.malformed }
        let values = hex.compactMap { Self.hexDigits.firstIndex(of: $0) }
        let bytes = stride(from: 0, to: values.count, by: 2).map { UInt8(values[$0] << 4 | values[$0 + 1]) }
        guard let path = String(bytes: bytes, encoding: .utf8), let root = try? RepoPath(path) else { throw Self.malformed }
        self.root = root
    }

    public var host: String {
        let version = switch version {
        case .commit(let hash): hash.value
        case .workingTree(let generation): "w\(generation)"
        }
        let folder = (root?.value.utf8).map { $0.flatMap { [Self.hexDigits[Int($0 >> 4)], Self.hexDigits[Int($0 & 15)]] } } ?? []
        return version + ".r" + String(decoding: folder, as: UTF8.self)
    }

    private static let malformed = GitError.invalidRequest(
        field: "url", reason: "expected a host of a full commit hash or w and a generation, then .r and the folder's path in lowercase hex"
    )

    private static func version(_ text: Substring) throws(GitError) -> SiteVersion {
        if text.hasPrefix("w") {
            let digits = text.dropFirst()
            guard digits == "0" || (!digits.hasPrefix("0") && digits.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }),
                  let generation = Int(digits)
            else { throw malformed }
            return .workingTree(generation: generation)
        }
        guard [40, 64].contains(text.utf8.count), let hash = try? CommitHash(String(text)) else { throw malformed }
        return .commit(hash)
    }
}

/// What an address serves in a version's site.
public enum SiteFile: Sendable, Equatable {
    /// A regular file at its repository path.
    case file(path: String, bytes: Data)
    /// A page that moved to the address with a trailing slash, its query kept.
    case redirect(to: String)
    /// Nothing at the address; the folder's 404.html when it has one within the limit.
    case notFound(page: Data?)
    case tooLarge(size: Int)
}

extension GitClient {
    /// The most bytes a served file has: 16 MiB, under the runner's 20 MiB output cap.
    public static let siteFileLimit = 16 << 20

    /// Serves an address, a percent-encoded path with an optional `?query`; throws `GitError` for git's failures.
    public func siteFile(_ location: SiteLocation, address: String) async throws(GitError) -> SiteFile {
        guard let candidates = Self.siteCandidates(address) else { return .notFound(page: nil) }
        let paths = try candidates.map { (candidate) throws(GitError) in try Self.sitePath(candidate.path, in: location.root) }
        let notFoundPage = try Self.sitePath("404.html", in: location.root)
        switch location.version {
        case .commit(let commit):
            return try await withoutLazyFetch { () async throws(GitError) -> SiteFile in
                let entries = try Self.regularEntries(in: try await git(.treeEntries(commit, paths: paths + [notFoundPage])))
                for (candidate, path) in zip(candidates, paths) {
                    guard let entry = entries[path.value] else { continue }
                    if let redirect = candidate.redirect { return .redirect(to: redirect) }
                    guard entry.size <= Self.siteFileLimit else { return .tooLarge(size: entry.size) }
                    return .file(path: path.value, bytes: try await runner.runBytes(.blob(entry.blob), in: root))
                }
                guard let page = entries[notFoundPage.value], page.size <= Self.siteFileLimit else { return .notFound(page: nil) }
                return .notFound(page: try await runner.runBytes(.blob(page.blob), in: root))
            }
        case .workingTree:
            // only what a commit could hold is served: no ignored file, and nothing in .git
            let unignored = try await unignoredFiles(paths + [notFoundPage])
            for (candidate, path) in zip(candidates, paths) where unignored.contains(path.value) {
                if let redirect = candidate.redirect {
                    if try workingSize(path) != nil { return .redirect(to: redirect) }
                } else if let file = try workingFile(path, limit: Self.siteFileLimit) {
                    return file.bytes.map { .file(path: path.value, bytes: $0) } ?? .tooLarge(size: file.size)
                }
            }
            guard unignored.contains(notFoundPage.value) else { return .notFound(page: nil) }
            return .notFound(page: try workingFile(notFoundPage, limit: Self.siteFileLimit)?.bytes)
        }
    }

    /// The content type of a served file by its extension, ignoring case.
    public static func siteContentType(of path: String) -> String {
        let name = path.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        guard let dot = name.lastIndex(of: ".") else { return "application/octet-stream" }
        return switch name[name.index(after: dot)...].lowercased() {
        case "html", "htm": "text/html; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "js", "mjs": "text/javascript; charset=utf-8"
        case "json", "map": "application/json; charset=utf-8"
        case "webmanifest": "application/manifest+json"
        case "xml": "application/xml"
        case "txt": "text/plain; charset=utf-8"
        case "svg": "image/svg+xml"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "gif": "image/gif"
        case "webp": "image/webp"
        case "avif": "image/avif"
        case "bmp": "image/bmp"
        case "ico": "image/x-icon"
        case "woff": "font/woff"
        case "woff2": "font/woff2"
        case "ttf": "font/ttf"
        case "otf": "font/otf"
        case "mp4": "video/mp4"
        case "webm": "video/webm"
        case "mp3": "audio/mpeg"
        case "wav": "audio/wav"
        case "ogg": "audio/ogg"
        case "pdf": "application/pdf"
        case "wasm": "application/wasm"
        default: "application/octet-stream"
        }
    }

    /// The content type of a served file, without UTF-8 when a page or a stylesheet declares its own encoding, which a header's would override.
    public static func siteContentType(of path: String, content: Data) -> String {
        let type = siteContentType(of: path)
        let declared = switch type {
        case "text/html; charset=utf-8": declaresCharset(page: content)
        case "text/css; charset=utf-8": content.starts(with: Data("@charset \"".utf8))
        default: false
        }
        return declared ? String(type.prefix { $0 != ";" }) : type
    }

    // whether a meta tag in a page's first 1,024 bytes names a charset, where a browser looks for one
    private static func declaresCharset(page: Data) -> Bool {
        var rest = String(decoding: page.prefix(1_024), as: UTF8.self).lowercased()[...]
        while let meta = rest.range(of: "<meta") {
            let tag = rest[meta.upperBound...].prefix { $0 != ">" }
            if tag.contains("charset") { return true }
            rest = rest[tag.endIndex...]
        }
        return false
    }

    private struct SiteCandidate {
        let path: String, redirect: String?
    }

    // the files an address may serve, in order, relative to the site's folder; nil for a path that can't name a file in it
    private static func siteCandidates(_ address: String) -> [SiteCandidate]? {
        let beforeFragment = address.prefix { $0 != "#" }
        let rawPath = beforeFragment.prefix { $0 != "?" }, query = beforeFragment.dropFirst(rawPath.count)
        let path = rawPath.isEmpty ? "/" : rawPath
        guard path.hasPrefix("/"), let decoded = String(path.dropFirst()).removingPercentEncoding,
              !decoded.unicodeScalars.contains(where: { $0 == "\u{0}" || $0 == "\\" })
        else { return nil }
        let segments = decoded.split(separator: "/", omittingEmptySubsequences: false)
        for (index, segment) in segments.enumerated() {
            if segment == "." || segment == ".." || (segment.isEmpty && index < segments.count - 1) { return nil }
        }
        if decoded.isEmpty || decoded.hasSuffix("/") { return [SiteCandidate(path: decoded + "index.html", redirect: nil)] }
        return [
            SiteCandidate(path: decoded, redirect: nil), SiteCandidate(path: decoded + ".html", redirect: nil),
            SiteCandidate(path: decoded + "/index.html", redirect: path + "/" + query),
        ]
    }

    private static func sitePath(_ path: String, in root: RepoPath?) throws(GitError) -> RepoPath {
        try RepoPath(root.map { $0.value + "/" + path } ?? path)
    }

    // the regular files among treeEntries' output, by path
    private static func regularEntries(in output: String) throws(GitError) -> [String: (blob: CommitHash, size: Int)] {
        let malformed = GitError.failed(
            exitCode: 0, stderr: "Unexpected output from git ls-tree: expected a mode, type, object id and size, a tab and a path, ending in NUL"
        )
        guard output.isEmpty || output.hasSuffix("\u{0}") else { throw malformed }
        var entries: [String: (blob: CommitHash, size: Int)] = [:]
        for record in output.split(separator: "\u{0}") {
            guard let tab = record.firstIndex(of: "\t") else { throw malformed }
            let fields = record[..<tab].split(separator: " ", omittingEmptySubsequences: false)
            guard fields.count == 4, let id = try? CommitHash(String(fields[2])) else { throw malformed }
            guard ["100644", "100755"].contains(fields[0]), fields[1] == "blob", let size = Int(fields[3]) else { continue }
            entries[String(record[record.index(after: tab)...])] = (id, size)
        }
        return entries
    }
}

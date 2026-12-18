import Foundation
import GitCore

/// Answers a page's `pdf` and `pdfPage` requests through its client, keeping the bytes of the last four PDFs read at a commit.
public actor PDFReader {
    private static let keptLimit = 4

    private let load: @Sendable (CommitHash?, RepoPath) async throws(GitError) -> FileContent
    private var kept: [(commit: CommitHash, path: RepoPath, bytes: Data)] = []

    public init(client: GitClient) {
        self.init { commit, path throws(GitError) in try await client.fileContent(at: commit, path: path) }
    }

    /// Reads files with `load`, as `GitClient.fileContent` does.
    init(load: @escaping @Sendable (CommitHash?, RepoPath) async throws(GitError) -> FileContent) {
        self.load = load
    }

    /// The reply to a `pdf` or `pdfPage` request; `invalidRequest` for any other.
    public func reply(to request: BridgeRequest) async -> BridgeReply {
        let commit: CommitHash?, path: RepoPath
        switch request {
        case .pdf(let at, let file), .pdfPage(let at, let file, _, _): (commit, path) = (at, file)
        default: return BridgeReply(.invalidRequest(field: "kind", reason: "expected pdf or pdfPage"))
        }
        let content: FileContent
        do throws(GitError) {
            content = try await self.content(at: commit, path: path)
        } catch {
            return BridgeReply(error)
        }
        var data: [String: JSONValue]
        switch (content, request) {
        case (.present(let bytes), .pdfPage(_, _, let page, let width)): data = Self.coded(await PDFPages.draw(bytes, page: page, width: width))
        case (.present(let bytes), _): data = Self.coded(await PDFPages.read(bytes))
        case (.absent, _): data = ["state": .string("absent")]
        case (.notRegular, _): data = ["state": .string("notRegular")]
        case (.tooLarge(let size), _): data = ["state": .string("tooLarge"), "size": .number(Double(size))]
        }
        if commit == nil, case .pdf = request { data["working"] = .string(Self.working(content)) }
        return .success(data)
    }

    // a commit's file from the kept bytes, else loaded and kept as the most recent; a working file loaded each time
    private func content(at commit: CommitHash?, path: RepoPath) async throws(GitError) -> FileContent {
        guard let commit else { return try await load(nil, path) }
        if let index = kept.firstIndex(where: { $0.commit == commit && $0.path == path }) {
            let entry = kept.remove(at: index)
            kept.append(entry)
            return .present(entry.bytes)
        }
        let content = try await load(commit, path)
        if case .present(let bytes) = content {
            // another request may have kept the same file while this one loaded it
            kept.removeAll { $0.commit == commit && $0.path == path }
            kept.append((commit, path, bytes))
            if kept.count > Self.keptLimit { kept.removeFirst() }
        }
        return content
    }

    // the file's size line as the `content` request gives it, or "" when absent
    private static func working(_ content: FileContent) -> String {
        switch content {
        case .present(let bytes): "\(bytes.count)\n"
        case .tooLarge(let size): "\(size)\n"
        case .absent, .notRegular: ""
        }
    }

    private static func coded(_ reading: PDFReading) -> [String: JSONValue] {
        switch reading {
        case .pages(let pages):
            let coded = pages.map { page -> JSONValue in
                .object([
                    "width": .number(page.width), "height": .number(page.height), "text": .string(page.text), "fingerprint": .string(page.fingerprint),
                ])
            }
            return ["state": .string("pages"), "pages": .array(coded)]
        case .unreadable: return ["state": .string("unreadable")]
        case .locked: return ["state": .string("locked")]
        case .tooManyPages(let count): return ["state": .string("tooManyPages"), "count": .number(Double(count))]
        }
    }

    private static func coded(_ drawing: PDFPageDrawing) -> [String: JSONValue] {
        switch drawing {
        case .drawn(let png, let width, let height):
            ["state": .string("drawn"), "png": .string(png.base64EncodedString()), "width": .number(Double(width)), "height": .number(Double(height))]
        case .unreadable: ["state": .string("unreadable")]
        case .locked: ["state": .string("locked")]
        case .tooManyPages(let count): ["state": .string("tooManyPages"), "count": .number(Double(count))]
        case .noPage: ["state": .string("noPage")]
        }
    }
}

import Foundation
import GitCore

/// Answers a page's `filePreview` requests through its client.
public actor FilePreviewReader {
    private let client: GitClient
    private let copies: PreviewCopies
    private let draw: @Sendable (URL) async -> FilePicture

    public init(client: GitClient, copies: PreviewCopies, side: Int = FilePictures.side) {
        self.init(client: client, copies: copies) { await FilePictures.draw($0, side: side) }
    }

    /// Draws with `draw`, as `FilePictures.draw` does.
    init(client: GitClient, copies: PreviewCopies, draw: @escaping @Sendable (URL) async -> FilePicture) {
        self.client = client
        self.copies = copies
        self.draw = draw
    }

    /// The reply to a `filePreview` request; `invalidRequest` for any other.
    public func reply(to request: BridgeRequest) async -> BridgeReply {
        guard case .filePreview(let commit, let path) = request else {
            return BridgeReply(.invalidRequest(field: "kind", reason: "expected filePreview"))
        }
        // macOS goes by the extension, so the copy keeps the file's own name
        let name = path.value.split(separator: "/").last.map(String.init) ?? path.value, copy: URL
        do {
            copy = try copies.make(name: name)
        } catch {
            return BridgeReply(.failed(exitCode: -1, stderr: "Could not make a folder for a copy of “\(name)”: \(error.localizedDescription)"))
        }
        defer { copies.delete(copy) }
        let version: FileCopy
        do throws(GitError) {
            version = try await client.copyFile(at: commit, path: path, limit: BridgeRequest.previewFileLimit, to: copy)
        } catch {
            return BridgeReply(error)
        }
        var data: [String: JSONValue], size: Int?
        switch version {
        case .copied(let bytes): (data, size) = (Self.coded(await draw(copy)), bytes)
        case .tooLarge(let bytes): (data, size) = (["state": .string("tooLarge")], bytes)
        case .absent: data = ["state": .string("absent")]
        case .notRegular: data = ["state": .string("notRegular")]
        }
        if let size { data["size"] = .number(Double(size)) }
        // the file's size line as the `content` request gives it, or "" when absent
        if commit == nil { data["working"] = .string(size.map { "\($0)\n" } ?? "") }
        return .success(data)
    }

    private static func coded(_ picture: FilePicture) -> [String: JSONValue] {
        switch picture {
        case .drawn(let png, let width, let height):
            ["state": .string("drawn"), "png": .string(png.base64EncodedString()), "width": .number(Double(width)), "height": .number(Double(height))]
        case .noPicture: ["state": .string("noPicture")]
        case .tookTooLong: ["state": .string("tookTooLong")]
        }
    }
}

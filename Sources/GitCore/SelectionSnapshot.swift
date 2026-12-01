import Foundation

/// The selection in every open window, most recently focused first, as the app writes it for the CLI.
public struct SelectionSnapshot: Sendable, Codable, Equatable {
    public static let version = 1

    public let version: Int
    public let windows: [WindowSelection]

    /// The state file, `selection.json` in a folder named by the bundle ID in the user's Application Support folder.
    public static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppIdentity.bundleID, isDirectory: true)
            .appendingPathComponent("selection.json", isDirectory: false)
    }

    public init(windows: [WindowSelection]) {
        version = Self.version
        self.windows = windows
    }

    private enum CodingKeys: String, CodingKey {
        case version, windows
    }

    /// Reads a snapshot; throws `DecodingError` for a version other than 1 or a window that fails validation.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "expected version \(Self.version), got \(version)")
        }
        windows = try container.decode([WindowSelection].self, forKey: .windows)
    }
}

/// One window's selection: its repo's top level, plus the page's report.
/// It is coded as one object, the report's fields beside `repo`.
public struct WindowSelection: Sendable, Codable, Equatable {
    public let repo: String
    public let report: SelectionReport

    public init(repo: String, report: SelectionReport) {
        self.repo = repo
        self.report = report
    }

    private enum CodingKeys: String, CodingKey {
        case repo
    }

    public init(from decoder: any Decoder) throws {
        repo = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .repo)
        report = try SelectionReport(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(repo, forKey: .repo)
        try report.encode(to: encoder)
    }
}

/// What the page reports: commit, compared parent, file and selected lines, validated.
public struct SelectionReport: Sendable, Codable, Equatable {
    /// The most lines a report carries.
    public static let maxLines = 400

    public let commit: CommitHash?
    public let parent: Parent?
    public let file: File?
    public let lines: [Line]
    public let truncated: Bool

    /// The shown file's path, and its path before a rename or copy.
    public struct File: Sendable, Encodable, Equatable {
        public let path: RepoPath
        public let oldPath: RepoPath?

        private enum CodingKeys: String, CodingKey {
            case path, oldPath
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path.value, forKey: .path)
            try container.encode(oldPath?.value, forKey: .oldPath)
        }
    }

    /// A selected diff line with its old and new line numbers, null on the side that lacks it.
    public struct Line: Sendable, Encodable, Equatable {
        public let kind: Kind
        public let old: Int?
        public let new: Int?
        public let text: String

        private enum CodingKeys: String, CodingKey {
            case kind, old, new, text
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(kind.rawValue, forKey: .kind)
            try container.encode(old, forKey: .old)
            try container.encode(new, forKey: .new)
            try container.encode(text, forKey: .text)
        }
    }

    /// A diff line's kind, as its prefix in a patch.
    public enum Kind: String, Sendable {
        case context = " ", removed = "-", added = "+"
    }

    /// Validates the page's `setSelection` params; throws `invalidRequest` naming the field at fault.
    public init(params values: [String: JSONValue]) throws(GitError) {
        let params = Params(values: values)
        commit = params.isPresent("commit") ? try params.hash("commit") : nil
        parent = params.isPresent("parent") ? try params.parent("parent") : nil
        if let object = try params.optionalObject("file") {
            let file = Params(values: object, prefix: "file.")
            self.file = File(path: try file.path("path"), oldPath: file.isPresent("oldPath") ? try file.path("oldPath") : nil)
        } else {
            file = nil
        }
        lines = try params.lines("lines")
        truncated = try params.bool("truncated")
    }

    private enum CodingKeys: String, CodingKey {
        case commit, parent, file, lines, truncated
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: JSONValue].self)
        do throws(GitError) {
            try self.init(params: values)
        } catch {
            guard case .failure(_, let message) = BridgeReply(error) else { throw error }
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: message))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(commit?.value, forKey: .commit)
        let parentValue: String? = switch parent {
        case .commit(let hash): hash.value
        case .emptyTree: "empty"
        case nil: nil
        }
        try container.encode(parentValue, forKey: .parent)
        try container.encode(file, forKey: .file)
        try container.encode(lines, forKey: .lines)
        try container.encode(truncated, forKey: .truncated)
    }
}

private extension Params {
    func bool(_ name: String) throws(GitError) -> Bool {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .bool(let bool) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected a boolean") }
        return bool
    }

    func lineNumber(_ name: String) throws(GitError) -> Int? {
        guard isPresent(name) else { return nil }
        guard case .number(let number) = values[name], let value = Int(exactly: number), value > 0 else {
            throw .invalidRequest(field: field(name), reason: "expected a positive integer or null")
        }
        return value
    }

    func lines(_ name: String) throws(GitError) -> [SelectionReport.Line] {
        guard isPresent(name) else { throw .invalidRequest(field: field(name), reason: "is missing") }
        guard case .array(let items) = values[name] else { throw .invalidRequest(field: field(name), reason: "expected an array of lines") }
        guard items.count <= SelectionReport.maxLines else {
            throw .invalidRequest(field: field(name), reason: "has more than \(SelectionReport.maxLines) lines")
        }
        var lines: [SelectionReport.Line] = []
        for (index, item) in items.enumerated() {
            guard case .object(let object) = item else { throw .invalidRequest(field: field("\(name)[\(index)]"), reason: "expected an object") }
            let line = Params(values: object, prefix: field("\(name)[\(index)]."))
            guard let kind = SelectionReport.Kind(rawValue: try line.string("kind")) else {
                throw .invalidRequest(field: line.field("kind"), reason: #"expected " ", "-" or "+""#)
            }
            lines.append(SelectionReport.Line(kind: kind, old: try line.lineNumber("old"), new: try line.lineNumber("new"), text: try line.string("text")))
        }
        return lines
    }
}

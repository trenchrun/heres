import Foundation

/// The agent settings the app writes and the CLI reads: links, the prompt hook, the size limit, quoted lines, the MCP server's and Agent status' switches.
/// Errors name the key and the file as `<key> in <path>`, or the file alone when it isn't a JSON object.
public struct AgentSettings: Sendable, Equatable {
    public static let version = 1
    public static let defaults = AgentSettings(
        links: true, promptHook: true, sizeLimit: 25_000, quotedLines: true, mcpPush: true, mcpPlaceTools: true, mcpSelectionTools: true,
        mcpReviewTools: true, mcpWorktreeTools: true, agentStatus: true, taskDescriptions: false, dockBadge: false)

    public var links: Bool
    public var promptHook: Bool
    public var sizeLimit: Int
    public var quotedLines: Bool
    public var mcpPush: Bool
    public var mcpPlaceTools: Bool
    public var mcpSelectionTools: Bool
    public var mcpReviewTools: Bool
    public var mcpWorktreeTools: Bool
    public var agentStatus: Bool
    public var taskDescriptions: Bool
    public var dockBadge: Bool

    private static let keys: Set = [
        "links", "promptHook", "sizeLimit", "quotedLines", "mcpPush", "mcpPlaceTools", "mcpSelectionTools", "mcpReviewTools", "mcpWorktreeTools",
        "agentStatus", "taskDescriptions", "dockBadge",
    ]

    /// `settings.json` beside the state file.
    public static func fileURL(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("settings.json", isDirectory: false)
    }

    /// The stored settings, nil when the file is missing.
    public static func read(from url: URL) throws(GitError) -> AgentSettings? {
        guard let values = try storedObject(url) else { return nil }
        return try parse(values, in: url)
    }

    /// Merges `changes` into the file, keeping unknown stored keys, and returns the settings written.
    @discardableResult public static func write(_ changes: [String: JSONValue], to url: URL) throws(GitError) -> AgentSettings {
        if let key = changes.keys.filter({ !keys.contains($0) }).min() {
            throw .invalidRequest(field: "\(key) in \(url.path)", reason: "isn't a setting Heres knows")
        }
        let merged = (try storedObject(url) ?? ["version": .number(Double(version))]).merging(changes) { $1 }
        let settings = try parse(merged, in: url)
        try store(merged.merging(settings.values) { $1 }, to: url)
        return settings
    }

    /// Writes the defaults alone and returns them.
    @discardableResult public static func reset(_ url: URL) throws(GitError) -> AgentSettings {
        try store(defaults.values, to: url)
        return defaults
    }

    private var values: [String: JSONValue] {
        [
            "version": .number(Double(Self.version)), "links": .bool(links), "promptHook": .bool(promptHook),
            "sizeLimit": .number(Double(sizeLimit)), "quotedLines": .bool(quotedLines), "mcpPush": .bool(mcpPush), "mcpPlaceTools": .bool(mcpPlaceTools),
            "mcpSelectionTools": .bool(mcpSelectionTools), "mcpReviewTools": .bool(mcpReviewTools), "mcpWorktreeTools": .bool(mcpWorktreeTools),
            "agentStatus": .bool(agentStatus), "taskDescriptions": .bool(taskDescriptions), "dockBadge": .bool(dockBadge),
        ]
    }

    static func storedObject(_ url: URL) throws(GitError) -> [String: JSONValue]? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            throw .invalidRequest(field: url.path, reason: "couldn't be read: \(error.localizedDescription)")
        }
        guard let values = try? JSONDecoder().decode([String: JSONValue].self, from: data) else {
            throw .invalidRequest(field: url.path, reason: "expected a JSON object")
        }
        return values
    }

    private static func parse(_ values: [String: JSONValue], in url: URL) throws(GitError) -> AgentSettings {
        func invalid(_ key: String, _ reason: String) -> GitError {
            .invalidRequest(field: "\(key) in \(url.path)", reason: reason)
        }
        func integer(_ key: String) throws(GitError) -> Int? {
            guard let value = values[key] else { return nil }
            guard case .number(let number) = value, let integer = Int(exactly: number) else { throw invalid(key, "expected a whole number") }
            return integer
        }
        func bool(_ key: String) throws(GitError) -> Bool? {
            guard let value = values[key] else { return nil }
            guard case .bool(let bool) = value else { throw invalid(key, "expected true or false") }
            return bool
        }

        guard let stored = try integer("version") else { throw invalid("version", "is missing") }
        guard stored == version else { throw invalid("version", "\(stored) isn't one this version of Heres reads") }
        var settings = defaults
        settings.links = try bool("links") ?? settings.links
        settings.promptHook = try bool("promptHook") ?? settings.promptHook
        settings.quotedLines = try bool("quotedLines") ?? settings.quotedLines
        settings.mcpPush = try bool("mcpPush") ?? settings.mcpPush
        settings.mcpPlaceTools = try bool("mcpPlaceTools") ?? settings.mcpPlaceTools
        settings.mcpSelectionTools = try bool("mcpSelectionTools") ?? settings.mcpSelectionTools
        settings.mcpReviewTools = try bool("mcpReviewTools") ?? settings.mcpReviewTools
        settings.mcpWorktreeTools = try bool("mcpWorktreeTools") ?? settings.mcpWorktreeTools
        settings.agentStatus = try bool("agentStatus") ?? settings.agentStatus
        settings.taskDescriptions = try bool("taskDescriptions") ?? settings.taskDescriptions
        settings.dockBadge = try bool("dockBadge") ?? settings.dockBadge
        if let limit = try integer("sizeLimit") {
            guard AgentCosts.sizeLimits.contains(limit) else { throw invalid("sizeLimit", AgentCosts.sizeLimitsExpected) }
            settings.sizeLimit = limit
        }
        return settings
    }

    static func store(_ values: [String: JSONValue], to url: URL) throws(GitError) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(values)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            throw .invalidRequest(field: url.path, reason: "couldn't be written: \(error.localizedDescription)")
        }
    }
}

/// The limits, in characters, and the skills' and MCP server's caps that Heres' agent features keep to, for the CLI, the tests and the Settings page.
public enum AgentCosts {
    public static let charactersPerToken = 4
    /// The most UTF-16 code units of context the prompt hook adds, under Claude Code's cap of 10,000.
    public static let hookLimit = 9_000
    /// The size limits a user can pick, the default first; 25,000 stays under Claude Code's inline Bash output of 30,000.
    public static let sizeLimits = [25_000, 12_000, 6_000]
    public static let maxQuotedLines = SelectionReport.maxLines
    // the skills' caps, in characters for a description and in bytes for a file; `skillReference` holds for each reference file of `heres`
    public static let linksDescription = 300
    public static let linksSkill = 2_000
    public static let skillDescription = 500
    public static let skillCore = 4_000
    public static let skillReference = 4_000
    /// The most bytes of each slash command's SKILL.md in the plugin.
    public static let pluginCommand = 1_500
    /// The most characters of the MCP server's instructions, with every group on.
    public static let mcpInstructions = 2_000
    /// The most characters of each MCP tool group's definitions, as `tools/list` encodes them.
    public static let mcpToolGroup = 7_000
    /// The most characters of a channel notice's content, for a repo path of 100 characters.
    public static let mcpNotice = 400
    /// The most characters of Task commits' session instruction.
    public static let sessionInstruction = 600
    /// The most characters of Version notes' session instruction.
    public static let versionNotesInstruction = 700
    /// The most characters of the section a cloud session adds to a repository's `CLAUDE.md`, which every session there loads.
    public static let cloudSection = 600
    /// The most characters of `keep_notes`' definition, as `tools/list` encodes it.
    public static let keepNotesTool = 2_000
    /// The most characters of each review sentence of Task commits and Plain replies.
    public static let reviewSentence = 100
    /// The largest screenshot, in pixels.
    public static let screenshotWidth = 1_200
    public static let screenshotHeight = 900
    /// The most visual tokens a screenshot costs an agent that reads it: ⌈width / 28⌉ × ⌈height / 28⌉ at the size cap.
    public static let screenshotTokens = 1_419
    /// The most bytes of the JPEG `read_screenshot` returns, under Claude's tool result cap of about 150,000 characters after base64.
    public static let mcpScreenshotBytes = 100_000

    static var sizeLimitsExpected: String {
        let listed = sizeLimits.map(String.init)
        return "expected \(listed.dropLast().joined(separator: ", ")) or \(listed.last ?? "")"
    }
}

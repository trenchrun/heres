import Foundation

/// A built-in mode: a choice of tool for every region of the window.
public enum Mode: String, CaseIterable, Sendable {
    case engineering, product

    static let expected = "expected engineering or product"
}

/// A region of the window, in display order.
public enum ToolRegion: String, CaseIterable, Sendable {
    case words, history, details, changes, fileViews, workingState, agent, actions
}

/// How a region takes its tools: one tool among several, or each tool on or off.
public enum RegionKind: String, Sendable {
    case choice, switches
}

/// A tool of a region, with an id unique across regions and tools.
public struct Tool: Sendable, Equatable {
    public let id: String
    public let region: ToolRegion
}

/// The regions' tools and each mode's defaults.
public enum ToolCatalog {
    public static func kind(of region: ToolRegion) -> RegionKind {
        switch region {
        case .words, .history, .details, .changes: .choice
        case .fileViews, .workingState, .agent, .actions: .switches
        }
    }

    /// The tools in display order, each region's together.
    public static let tools: [Tool] = [
        Tool(id: "gitTerms", region: .words), Tool(id: "plainWords", region: .words),
        Tool(id: "laneGraph", region: .history), Tool(id: "timeline", region: .history),
        Tool(id: "commitPane", region: .details), Tool(id: "timelineCard", region: .details),
        Tool(id: "lineDiff", region: .changes), Tool(id: "whatChanged", region: .changes),
        Tool(id: "renderedMarkdown", region: .fileViews), Tool(id: "readingView", region: .fileViews), Tool(id: "imageCompare", region: .fileViews),
        Tool(id: "svgCompare", region: .fileViews), Tool(id: "tableView", region: .fileViews), Tool(id: "spreadsheetView", region: .fileViews),
        Tool(id: "settingsView", region: .fileViews), Tool(id: "notebookView", region: .fileViews), Tool(id: "wordView", region: .fileViews),
        Tool(id: "pdfView", region: .fileViews), Tool(id: "slidesView", region: .fileViews), Tool(id: "shownText", region: .fileViews),
        Tool(id: "translationsView", region: .fileViews), Tool(id: "quickLook", region: .fileViews), Tool(id: "sitePreview", region: .fileViews),
        Tool(id: "sitePictures", region: .fileViews),
        Tool(id: "uncommitted", region: .workingState), Tool(id: "unsaved", region: .workingState), Tool(id: "keptVersions", region: .workingState),
        Tool(id: "worktrees", region: .workingState), Tool(id: "drafts", region: .workingState), Tool(id: "onlineDrafts", region: .workingState),
        Tool(id: "draftStatus", region: .workingState), Tool(id: "ranges", region: .workingState),
        Tool(id: "status", region: .agent), Tool(id: "plainStatus", region: .agent), Tool(id: "notes", region: .agent),
        Tool(id: "selection", region: .agent), Tool(id: "reviews", region: .agent), Tool(id: "cloudSend", region: .agent),
        Tool(id: "screenshots", region: .agent), Tool(id: "taskCommits", region: .agent), Tool(id: "plainReplies", region: .agent),
        Tool(id: "versionNotes", region: .agent),
        Tool(id: "fetch", region: .actions), Tool(id: "pull", region: .actions), Tool(id: "getLatest", region: .actions),
        Tool(id: "switch", region: .actions), Tool(id: "newBranch", region: .actions), Tool(id: "cleanUp", region: .actions),
        Tool(id: "getBack", region: .actions), Tool(id: "saveCopy", region: .actions), Tool(id: "startPreview", region: .actions),
    ]

    private static let switches = Set(tools.filter { kind(of: $0.region) == .switches }.map(\.id))
    private static let firstChoices = Dictionary(uniqueKeysWithValues: ToolRegion.allCases.filter { kind(of: $0) == .choice }.compactMap { region in
        ids(in: region).first.map { (region, $0) }
    })

    private static let productOnlySwitches: Set = [
        "unsaved", "keptVersions", "drafts", "onlineDrafts", "draftStatus", "plainStatus", "getLatest", "taskCommits", "plainReplies", "versionNotes",
        "screenshots", "getBack", "saveCopy", "startPreview",
    ]
    private static let engineeringSwitches = switches.subtracting(ids(in: .fileViews)).subtracting(productOnlySwitches)
    private static let productChoices = firstChoices.merging([.words: "plainWords", .history: "timeline", .details: "timelineCard", .changes: "whatChanged"]) { $1 }
    private static let productSwitches = engineeringSwitches
        .subtracting(["uncommitted", "worktrees", "ranges", "status", "selection", "fetch", "pull", "switch", "newBranch", "cleanUp"])
        .union(productOnlySwitches)
        .union(ids(in: .fileViews))
        .subtracting(["quickLook"])

    public static func defaults(_ mode: Mode) -> ResolvedTools {
        switch mode {
        case .engineering: ResolvedTools(choices: firstChoices, on: engineeringSwitches)
        case .product: ResolvedTools(choices: productChoices, on: productSwitches)
        }
    }

    /// Checks changes to a mode's tools; throws `invalidRequest` naming the first key that isn't a region or switch, or whose value doesn't fit it.
    public static func validate(_ changes: [String: JSONValue]) throws(GitError) {
        for (key, value) in changes.sorted(by: { $0.key < $1.key }) {
            if let region = choiceRegion(key) {
                let options = ids(in: region)
                guard case .string(let tool) = value, options.contains(tool) else { throw .invalidRequest(field: key, reason: expected(options)) }
            } else if isSwitch(key) {
                guard case .bool = value else { throw .invalidRequest(field: key, reason: "expected true or false") }
            } else {
                throw .invalidRequest(field: key, reason: "isn't a tool Heres knows")
            }
        }
    }

    static func ids(in region: ToolRegion) -> [String] {
        tools.filter { $0.region == region }.map(\.id)
    }

    static func choiceRegion(_ key: String) -> ToolRegion? {
        ToolRegion(rawValue: key).flatMap { kind(of: $0) == .choice ? $0 : nil }
    }

    static func isSwitch(_ id: String) -> Bool {
        switches.contains(id)
    }

    private static func expected(_ values: [String]) -> String {
        guard values.count > 1 else { return "expected \(values.first ?? "")" }
        return "expected \(values.dropLast().joined(separator: ", ")) or \(values.last ?? "")"
    }
}

/// A mode's tools once its customizations apply: each choice region's tool and the switches that are on.
public struct ResolvedTools: Sendable, Equatable {
    public var choices: [ToolRegion: String]
    public var on: Set<String>

    /// Whether a switch is on or a choice tool is chosen.
    public func isActive(_ tool: String) -> Bool {
        on.contains(tool) || choices.values.contains(tool)
    }
}

/// The modes file the app writes: the default mode, each repository's own mode, and each mode's tools that differ from its defaults.
/// Errors name the key and the file as `<key> in <path>`, or the file alone when it isn't a JSON object.
public struct ModeSettings: Sendable, Equatable {
    public static let version = 1
    public private(set) var defaultMode: Mode?
    // keyed by the common dir's `RepoKey` path
    private var repositories: [String: Mode] = [:]
    private var tools: [Mode: ResolvedTools] = [:]

    private static var emptyFile: [String: JSONValue] { ["version": .number(Double(version))] }

    /// `modes.json` beside the state file.
    public static func fileURL(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("modes.json", isDirectory: false)
    }

    /// The stored settings; a missing file reads as none chosen and nothing customized.
    public static func read(from url: URL) throws(GitError) -> ModeSettings {
        try parse(AgentSettings.storedObject(url) ?? emptyFile, in: url)
    }

    /// The repository's own mode, else the default, else Engineering, and whether it's the repository's own.
    public func mode(ofRepository commonDir: String) -> (mode: Mode, own: Bool) {
        if let own = repositories[RepoKey(root: commonDir).path] { return (own, true) }
        return (defaultMode ?? .engineering, false)
    }

    public func resolved(_ mode: Mode) -> ResolvedTools {
        tools[mode] ?? ToolCatalog.defaults(mode)
    }

    /// The tools of the repository's mode, as `mode(ofRepository:)` picks it.
    public func tools(ofRepository commonDir: String) -> ResolvedTools {
        resolved(mode(ofRepository: commonDir).mode)
    }

    /// Whether any of the mode's tools differs from its defaults.
    public func isCustomized(_ mode: Mode) -> Bool {
        resolved(mode) != ToolCatalog.defaults(mode)
    }

    private static func parse(_ values: [String: JSONValue], in url: URL) throws(GitError) -> ModeSettings {
        func invalid(_ key: String, _ reason: String) -> GitError {
            .invalidRequest(field: "\(key) in \(url.path)", reason: reason)
        }
        func readMode(_ value: JSONValue, _ key: String) throws(GitError) -> Mode {
            guard case .string(let raw) = value, let mode = Mode(rawValue: raw) else { throw invalid(key, Mode.expected) }
            return mode
        }
        func object(_ value: JSONValue?, _ key: String) throws(GitError) -> [String: JSONValue] {
            guard let value else { return [:] }
            guard case .object(let object) = value else { throw invalid(key, "expected an object") }
            return object
        }

        guard let stored = values["version"] else { throw invalid("version", "is missing") }
        guard case .number(let number) = stored, let storedVersion = Int(exactly: number) else { throw invalid("version", "expected a whole number") }
        guard storedVersion == version else { throw invalid("version", "\(storedVersion) isn't one this version of Heres reads") }
        var settings = ModeSettings()
        if let value = values["defaultMode"] { settings.defaultMode = try readMode(value, "defaultMode") }
        for (path, value) in try object(values["repositories"], "repositories").sorted(by: { $0.key < $1.key }) {
            settings.repositories[path] = try readMode(value, "repositories.\(path)")
        }
        // unknown modes and keys, and a choice of a tool this version lacks, stay in the file and leave the defaults
        let storedTools = try object(values["tools"], "tools")
        for mode in Mode.allCases {
            let prefix = "tools.\(mode.rawValue)"
            var resolved = ToolCatalog.defaults(mode)
            for (key, value) in try object(storedTools[mode.rawValue], prefix).sorted(by: { $0.key < $1.key }) {
                if let region = ToolCatalog.choiceRegion(key) {
                    guard case .string(let tool) = value else { throw invalid("\(prefix).\(key)", "expected a tool's id") }
                    if ToolCatalog.ids(in: region).contains(tool) { resolved.choices[region] = tool }
                } else if ToolCatalog.isSwitch(key) {
                    guard case .bool(let on) = value else { throw invalid("\(prefix).\(key)", "expected true or false") }
                    if on { resolved.on.insert(key) } else { resolved.on.remove(key) }
                }
            }
            settings.tools[mode] = resolved
        }
        return settings
    }
}

extension ModeSettings {
    @discardableResult public static func setDefaultMode(_ mode: Mode, in url: URL) throws(GitError) -> ModeSettings {
        try update(url) { file, _ in file["defaultMode"] = .string(mode.rawValue) }
    }

    /// Gives the repository `mode`, or removes its own mode when `mode` is the default's.
    @discardableResult public static func setRepositoryMode(_ mode: Mode, commonDir: String, in url: URL) throws(GitError) -> ModeSettings {
        let key = RepoKey(root: commonDir).path
        return try update(url) { file, settings in
            editObject("repositories", in: &file) { $0[key] = mode == (settings.defaultMode ?? .engineering) ? nil : .string(mode.rawValue) }
        }
    }

    /// Applies validated changes to a mode's tools, storing only the values that differ from its defaults.
    @discardableResult public static func setTools(_ changes: [String: JSONValue], mode: Mode, in url: URL) throws(GitError) -> ModeSettings {
        try ToolCatalog.validate(changes)
        let defaults = ToolCatalog.defaults(mode)
        return try update(url) { file, _ in
            editObject("tools", in: &file) { tools in
                editObject(mode.rawValue, in: &tools) { entry in
                    for (key, value) in changes {
                        let defaultValue: JSONValue = ToolCatalog.choiceRegion(key).flatMap { defaults.choices[$0] }.map(JSONValue.string)
                            ?? .bool(defaults.on.contains(key))
                        entry[key] = value == defaultValue ? nil : value
                    }
                }
            }
        }
    }

    @discardableResult public static func resetTools(_ mode: Mode, in url: URL) throws(GitError) -> ModeSettings {
        try update(url) { file, _ in editObject("tools", in: &file) { $0[mode.rawValue] = nil } }
    }

    /// Writes a file holding only its version.
    @discardableResult public static func resetAll(_ url: URL) throws(GitError) -> ModeSettings {
        try AgentSettings.store(emptyFile, to: url)
        return try parse(emptyFile, in: url)
    }

    // reads the file, changes it with what it read, and stores it with its unknown keys once it parses
    private static func update(_ url: URL, _ change: (inout [String: JSONValue], ModeSettings) -> Void) throws(GitError) -> ModeSettings {
        var file = try AgentSettings.storedObject(url) ?? emptyFile
        change(&file, try parse(file, in: url))
        let settings = try parse(file, in: url)
        try AgentSettings.store(file, to: url)
        return settings
    }

    // an emptied object is removed from its parent
    private static func editObject(_ key: String, in parent: inout [String: JSONValue], _ change: (inout [String: JSONValue]) -> Void) {
        var object: [String: JSONValue] = [:]
        if case .object(let stored) = parent[key] { object = stored }
        change(&object)
        parent[key] = object.isEmpty ? nil : .object(object)
    }
}

extension ModeSettings {
    /// The window page's `mode` reply for a repository.
    public func windowReply(commonDir: String) -> [String: JSONValue] {
        let (mode, own) = mode(ofRepository: commonDir)
        return Self.windowReply(mode: mode, own: own, tools: resolved(mode), error: nil)
    }

    /// Engineering's defaults with the failure, for a file that can't be read.
    public static func windowReply(failure: String) -> [String: JSONValue] {
        windowReply(mode: .engineering, own: false, tools: ToolCatalog.defaults(.engineering), error: failure)
    }

    /// The Settings page's `modes` reply.
    public func settingsReply() -> [String: JSONValue] {
        let modes = Mode.allCases.map { mode -> JSONValue in
            let tools = resolved(mode), defaults = ToolCatalog.defaults(mode)
            let regions = ToolRegion.allCases.map { region -> JSONValue in
                let ids = ToolCatalog.ids(in: region)
                switch ToolCatalog.kind(of: region) {
                case .choice:
                    let value = tools.choices[region]
                    return .object([
                        "id": .string(region.rawValue), "kind": .string(RegionKind.choice.rawValue), "value": value.map(JSONValue.string) ?? .null,
                        "options": .array(ids.map(JSONValue.string)), "customized": .bool(value != defaults.choices[region]),
                    ])
                case .switches:
                    let switches = ids.map { id -> JSONValue in
                        let on = tools.on.contains(id)
                        return .object(["id": .string(id), "on": .bool(on), "customized": .bool(on != defaults.on.contains(id))])
                    }
                    return .object(["id": .string(region.rawValue), "kind": .string(RegionKind.switches.rawValue), "tools": .array(switches)])
                }
            }
            return .object(["id": .string(mode.rawValue), "customized": .bool(tools != defaults), "regions": .array(regions)])
        }
        let costs: [String: JSONValue] = [
            "charactersPerToken": .number(Double(AgentCosts.charactersPerToken)),
            "sessionInstruction": .number(Double(AgentCosts.sessionInstruction)), "reviewSentence": .number(Double(AgentCosts.reviewSentence)),
            "screenshotTokens": .number(Double(AgentCosts.screenshotTokens)),
            "versionNotesInstruction": .number(Double(AgentCosts.versionNotesInstruction)), "keepNotesTool": .number(Double(AgentCosts.keepNotesTool)),
        ]
        return ["defaultMode": defaultMode.map { .string($0.rawValue) } ?? .null, "modes": .array(modes), "costs": .object(costs)]
    }

    private static func windowReply(mode: Mode, own: Bool, tools: ResolvedTools, error: String?) -> [String: JSONValue] {
        [
            "mode": .string(mode.rawValue), "own": .bool(own),
            "choices": .object(Dictionary(uniqueKeysWithValues: tools.choices.map { ($0.key.rawValue, JSONValue.string($0.value)) })),
            "on": .array(tools.on.sorted().map(JSONValue.string)), "error": error.map(JSONValue.string) ?? .null,
            "messageInstructions": tools.messageInstructions.map(JSONValue.string) ?? .null,
        ]
    }
}

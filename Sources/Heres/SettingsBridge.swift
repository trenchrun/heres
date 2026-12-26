import AppKit
import GitCore
import WebKit

/// What the setup requests check, run and show: the places of git, Claude Code, the Claude app and Heres, the installer, the pasteboard, dialogs and updates.
@MainActor
struct SetupServices {
    var gitCandidates: [URL]
    var developerTools: DeveloperTools
    var bundleURL: URL
    var home: URL
    var claudeCandidates: [URL]
    var claudeRunner: (URL) -> any ClaudeRunner
    var gitTools: GitToolsInstaller
    var pasteboard: NSPasteboard
    var openFolder: () -> Void
    /// Asks before Connect changes anything; true goes ahead.
    var confirm: (ConnectPlan, NSWindow?) async -> Bool
    var updates: UpdateChecker
    /// Opens the update window on a manual check.
    var checkForUpdates: () -> Void
    /// The Claude app's location, nil when it isn't installed.
    var findClaudeApp: () -> URL?
    /// Opens a file with an app, as Finder's Open With does.
    var open: (_ file: URL, _ app: URL) async throws -> Void
}

/// Answers the Settings and setup pages' requests: the agent settings file, applying its changes to the skills and agent statuses, the modes, and the setup.
@MainActor
final class SettingsBridge: NSObject, WKScriptMessageHandlerWithReply {
    private static let agentStatusKeys: Set = ["agentStatus", "taskDescriptions", "dockBadge"]

    private let fileURL: URL
    private let skills: AgentSkills
    private let agentStatus: AgentStatusStore
    private let modes: ModeStore
    private let setup: SetupServices

    init(fileURL: URL, skills: AgentSkills, agentStatus: AgentStatusStore, modes: ModeStore, setup: SetupServices) {
        self.fileURL = fileURL
        self.skills = skills
        self.agentStatus = agentStatus
        self.modes = modes
        self.setup = setup
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        let request: SettingsRequest
        do throws(GitError) {
            request = try Self.decode(message.body)
        } catch {
            replyHandler(Bridge.foundationObject(BridgeReply(error).json), nil)
            return
        }
        let window = message.webView?.window
        Task {
            replyHandler(Bridge.foundationObject(await reply(to: request, window: window).json), nil)
        }
    }

    /// The reply to one decoded request from a page in `window`.
    func reply(to request: SettingsRequest, window: NSWindow?) async -> BridgeReply {
        switch request {
        case .setup:
            return .success(setupData())
        case .claudeStatus:
            return .success(await claudeStatusData())
        case .connectClaude:
            return await connectClaude(window: window)
        case .installGitTools:
            do throws(SetupError) {
                try await setup.gitTools.request()
            } catch {
                return .failure(code: "gitToolsFailed", message: error.message)
            }
            return .success([:])
        case .copyText(let text):
            setup.pasteboard.clearContents()
            setup.pasteboard.setString(text, forType: .string)
            return .success([:])
        case .openFolder:
            setup.openFolder()
            return .success([:])
        case .closeSetup:
            window?.close()
            return .success([:])
        case .setUpdateCheck(let on):
            setup.updates.checksAutomatically = on
            return .success(setupData())
        case .checkForUpdates:
            setup.checkForUpdates()
            return .success([:])
        case .addToClaudeApp:
            return await addToClaudeApp()
        case .read, .update, .reset, .modes, .setDefaultMode, .setTools, .resetTools, .resetModes:
            return reply(to: request)
        }
    }

    /// Asks Connect's question in a sheet on the window, in the vocabulary of `tools`; no window answers no.
    static func confirmConnect(_ plan: ConnectPlan, tools: ResolvedTools, window: NSWindow?) async -> Bool {
        guard let window else { return false }
        let text = AppWords.connectQuestion(plan, command: ClaudeCode.marketplaceCommand, tools)
        let alert = NSAlert()
        alert.messageText = text.message
        alert.informativeText = text.detail
        alert.addButton(withTitle: text.button)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    /// The reply to one decoded settings or modes request.
    func reply(to request: SettingsRequest) -> BridgeReply {
        let settings: AgentSettings
        do throws(GitError) {
            switch request {
            case .read:
                settings = try AgentSettings.read(from: fileURL) ?? .defaults
            case .update(let changes):
                settings = try AgentSettings.write(changes, to: fileURL)
                if changes["links"] != nil { skills.install(links: settings.links) }
                if changes["agentStatus"] != nil, !settings.agentStatus { agentStatus.removeRecords() }
                if !Self.agentStatusKeys.isDisjoint(with: changes.keys) { agentStatus.refresh() }
            case .reset:
                settings = try AgentSettings.reset(fileURL)
                skills.install(links: settings.links)
                agentStatus.refresh()
            case .modes, .setDefaultMode, .setTools, .resetTools, .resetModes:
                return modes.reply(to: request)
            case .setup, .claudeStatus, .connectClaude, .installGitTools, .copyText, .openFolder, .closeSetup, .setUpdateCheck, .checkForUpdates,
                 .addToClaudeApp:
                return BridgeReply(GitError.invalidRequest(field: "kind", reason: "is a setup request, answered with its window"))
            }
        } catch {
            var message = "\(error)"
            if case .failure(_, let text) = BridgeReply(error) { message = text }
            return .failure(code: "settingsFailed", message: message)
        }
        return .success(settings.replyData(skillsFailure: skills.failure))
    }

    private var helpers: URL {
        setup.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
    }

    private func setupData() -> [String: JSONValue] {
        let git: [String: JSONValue]
        do throws(GitError) {
            let path = try GitLocator.find(candidates: setup.gitCandidates, developerTools: setup.developerTools)
            git = ["state": .string("found"), "path": .string(path.path)]
        } catch {
            git = ["state": .string(setup.gitTools.requested ? "installing" : "missing"), "path": .null]
        }
        let updates: [String: JSONValue] = [
            "automatic": .bool(setup.updates.checksAutomatically), "version": .string(setup.updates.current.description),
            "eligibility": .string(Self.name(setup.updates.eligibility)),
        ]
        let cloud: [String: JSONValue] = [
            "message": .string(CloudSetup.message), "tokens": .number(Double(AgentCosts.cloudSection / AgentCosts.charactersPerToken)),
        ]
        return [
            "git": .object(git), "location": .string(AppLocation.check(bundleURL: setup.bundleURL).rawValue), "helpers": .string(helpers.path),
            "updates": .object(updates), "claudeApp": .object(["state": .string(claudeAppState(setup.findClaudeApp()).rawValue)]),
            "cloud": .object(cloud),
        ]
    }

    private func claudeAppState(_ app: URL?) -> ClaudeAppState {
        ClaudeAppState.check(claudeApp: app, bundleURL: setup.bundleURL, home: setup.home)
    }

    // the Claude app shows its own window, which asks before installing the extension
    private func addToClaudeApp() async -> BridgeReply {
        guard let app = setup.findClaudeApp() else { return .failure(code: "claudeAppMissing", message: "The Claude app isn't installed.") }
        guard claudeAppState(app) == .ready else {
            return .failure(code: "notInApplications", message: "Move Heres to your Applications folder first: the Claude app runs Heres from there.")
        }
        let bundle = setup.bundleURL.appendingPathComponent("Contents/Resources/Heres.mcpb", isDirectory: false)
        do {
            try await setup.open(bundle, app)
        } catch {
            let reason = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmed = reason.hasSuffix(".") ? String(reason.dropLast()) : reason
            return .failure(code: "openFailed", message: "The Claude app couldn't open Heres' extension: \(trimmed).")
        }
        return .success([:])
    }

    private static func name(_ eligibility: Eligibility) -> String {
        switch eligibility {
        case .canInstall: "canInstall"
        case .homebrew: "homebrew"
        case .unsigned: "unsigned"
        case .location(let location): location.rawValue
        case .notWritable: "notWritable"
        }
    }

    private func claudeStatusData() async -> [String: JSONValue] {
        guard let executable = ClaudeCode.find(candidates: setup.claudeCandidates, fileManager: .default) else { return claudeData(state: "notFound") }
        do throws(SetupError) {
            return claudeData(try await ClaudeCode(runner: setup.claudeRunner(executable)).status())
        } catch {
            return claudeData(state: "failed", message: error.message)
        }
    }

    private func claudeData(_ status: ClaudeStatus) -> [String: JSONValue] {
        switch status {
        case .notConnected: claudeData(state: "notConnected")
        case .disabled(let version): claudeData(state: "disabled", version: version)
        case .connected(let version): claudeData(state: "connected", version: version)
        }
    }

    private func claudeData(state: String, version: String? = nil, message: String? = nil) -> [String: JSONValue] {
        [
            "state": .string(state), "version": version.map(JSONValue.string) ?? .null, "message": message.map(JSONValue.string) ?? .null,
            "terminal": .string(ClaudeCode.terminalCommand), "pasteMessage": .string(ClaudeCode.pasteMessage),
        ]
    }

    // refused before anything runs outside a stable place or without claude; the sheet comes after the plan, before any change
    private func connectClaude(window: NSWindow?) async -> BridgeReply {
        guard AppLocation.check(bundleURL: setup.bundleURL) == .stable else { return .failure(code: "cantConnectHere", message: AppLocation.refusal) }
        guard let executable = ClaudeCode.find(candidates: setup.claudeCandidates, fileManager: .default) else {
            let places = setup.claudeCandidates.map(\.path).joined(separator: ", ")
            return .failure(code: "claudeNotFound", message: "Claude Code wasn't found at \(places).")
        }
        let claude = ClaudeCode(runner: setup.claudeRunner(executable))
        do throws(SetupError) {
            let plan = try await claude.plan()
            guard await setup.confirm(plan, window) else { return .success(["cancelled": .bool(true), "status": .object(await claudeStatusData())]) }
            return .success(["cancelled": .bool(false), "status": .object(claudeData(try await claude.connect(plan)))])
        } catch {
            return .failure(code: "claudeFailed", message: error.message)
        }
    }

    private static func decode(_ body: Any) throws(GitError) -> SettingsRequest {
        guard let body = body as? [String: Any], let kind = body["kind"] as? String else {
            throw .invalidRequest(field: "kind", reason: "expected a string")
        }
        guard let params = body["params"] as? [String: Any], JSONSerialization.isValidJSONObject(params),
              let data = try? JSONSerialization.data(withJSONObject: params),
              let values = try? JSONDecoder().decode([String: JSONValue].self, from: data)
        else {
            throw .invalidRequest(field: "params", reason: "expected a JSON object")
        }
        return try SettingsRequest.decode(kind: kind, params: values)
    }
}

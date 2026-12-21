import Foundation
import GitCore

/// Splits a byte stream into messages at LF bytes only, dropping a CR before the LF and blank lines.
struct MCPFramer {
    /// The most bytes a line may hold.
    static let lineLimit = 2 << 20

    private var line = Data(), isTooLong = false

    mutating func append(_ byte: UInt8) -> FramedLine? {
        guard byte == 0x0A else {
            guard !isTooLong else { return nil }
            line.append(byte)
            // one byte over for a CR before the LF, which `take` drops
            if line.count > Self.lineLimit + 1 { (line, isTooLong) = (Data(), true) }
            return nil
        }
        return take()
    }

    /// The last line, when the input ends without a LF.
    mutating func finish() -> FramedLine? {
        take()
    }

    private mutating func take() -> FramedLine? {
        defer { (line, isTooLong) = (Data(), false) }
        if isTooLong { return .tooLong }
        if line.last == 0x0D { line.removeLast() }
        if line.count > Self.lineLimit { return .tooLong }
        return line.isEmpty ? nil : .message(line)
    }
}

/// The MCP client, as `initialize`'s `clientInfo.name` names it.
enum MCPClient: Equatable, Sendable {
    case claudeCode
    /// Claude's desktop app: its chat and Cowork.
    case claudeDesktop
    case other

    init(name: String) {
        switch name {
        case MCPServer.claudeCodeClient: self = .claudeCode
        case MCPServer.claudeDesktopClient: self = .claudeDesktop
        case _ where name.hasPrefix(MCPServer.claudeDesktopAgentPrefix): self = .claudeDesktop
        default: self = .other
        }
    }
}

/// A line of input as `MCPFramer` splits it.
enum FramedLine: Equatable {
    case message(Data)
    /// A line over 2 MiB, skipped up to its LF.
    case tooLong
}

/// One MCP client: answers requests in order of arrival and runs tool calls concurrently, writing each message as one line.
actor MCPServer {
    /// The revisions `initialize` answers with the client's own; any other gets the first.
    static let protocolVersions = ["2025-11-25", "2025-06-18"]
    /// Claude Code's `clientInfo.name`; it takes Task commits' instruction from the hook instead.
    static let claudeCodeClient = "claude-code"
    /// The `clientInfo.name` of Claude's desktop app, its chat and Cowork, which end a call after 240 seconds and have no channels.
    static let claudeDesktopClient = "claude-ai"
    /// The `clientInfo.name` prefix of the desktop app's local agent, which serves its conversations, before the extension's name.
    static let claudeDesktopAgentPrefix = "local-agent-mode-"

    private var tools: [MCPTool]
    private var resources: [MCPResource]
    private let environment: MCPEnvironment
    private let write: @Sendable (Data) async -> Void
    private var isInitialized = false
    private var client = MCPClient.other
    private var isPushing = false
    private var nextCall = 0
    private var calls: [Int: Task<Void, Never>] = [:]
    private var watcher: Task<Void, Never>?
    // the calls that owe a response, by request id; a call the client cancels leaves it
    private var awaitingResponse: [JSONValue: Int] = [:]

    /// At `initialize`, keeps the tools of the groups the settings leave on and the client can finish, and the resources while the selection group is on.
    init(tools: [MCPTool], resources: [MCPResource], environment: MCPEnvironment, write: @escaping @Sendable (Data) async -> Void) {
        self.tools = tools
        self.resources = resources
        self.environment = environment
        self.write = write
    }

    /// Handles one line of input; a tool call is answered when it ends.
    func receive(_ line: FramedLine) async {
        guard case .message(let data) = line else { return await fail(.null, .parse, "the message is over 2 MiB") }
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: data) else { return await fail(.null, .parse, "the message isn't valid JSON") }
        guard case .object(let object) = message else {
            if case .array = message { return await fail(.null, .invalidRequest, "batches aren't supported") }
            return await fail(.null, .invalidRequest, "expected a JSON-RPC message object")
        }
        guard case .string(let method) = object["method"] else {
            // the server sends no requests, so a response answers nothing
            if object["result"] != nil || object["error"] != nil { return }
            return await fail(.null, .invalidRequest, "expected a request, a notification or a response")
        }
        guard let id = object["id"] else { return notify(method, object["params"]) }
        guard Self.isValidID(id) else { return await fail(.null, .invalidRequest, "id: expected a string or an integer") }
        await request(method, id: id, object["params"])
    }

    /// The end of input: cancels running calls and the watcher, waits for them, then returns.
    func finish() async {
        let running = Array(calls.values) + [watcher].compactMap { $0 }
        for call in running { call.cancel() }
        for call in running { await call.value }
    }

    /// Reads stdin with `MCPFramer` and writes stdout until stdin ends; returns 0.
    static func serve(environment: MCPEnvironment) async -> Int32 {
        let output = StandardOutput()
        let server = MCPServer(tools: MCPTool.all, resources: [.selection], environment: environment) { await output.write($0) }
        var framer = MCPFramer()
        do {
            for try await byte in FileHandle.standardInput.bytes {
                if let line = framer.append(byte) { await server.receive(line) }
            }
        } catch {
            environment.log("stdin can't be read: \(error.localizedDescription)")
        }
        if let line = framer.finish() { await server.receive(line) }
        await server.finish()
        return 0
    }

    private func notify(_ method: String, _ params: JSONValue?) {
        if method == "notifications/initialized" { return watchSends() }
        guard method == "notifications/cancelled", case .object(let params) = params, let id = params["requestId"],
              let call = awaitingResponse.removeValue(forKey: id)
        else { return }
        calls[call]?.cancel()
    }

    private func watchSends() {
        guard isInitialized, isPushing, watcher == nil else { return }
        let environment = environment
        watcher = Task {
            let repo: CLI.Repo
            do throws(CLIError) {
                repo = try await CLI.Repo(folder: environment.defaultFolder)
            } catch {
                return environment.log("\(Self.clause(error)), so Sends aren't pushed")
            }
            await CLI.watchSends(
                environment: environment, root: repo.root.path, commonDir: repo.client.repo.commonDir,
                notify: { notice in await self.send(["method": .string("notifications/claude/channel"), "params": notice.params]) },
                log: environment.log)
        }
    }

    private func request(_ method: String, id: JSONValue, _ params: JSONValue?) async {
        switch method {
        case "ping":
            return await respond(id, [:])
        case "server/discover":
            return await fail(id, .methodNotFound, "server/discover isn't supported; send initialize")
        case "initialize":
            return await initialize(id, params)
        default:
            guard isInitialized else { return await fail(id, .invalidRequest, "send initialize first") }
        }
        switch method {
        case "tools/list":
            await respond(id, ["tools": .array(tools.map(\.listing))])
        case "tools/call":
            await call(id, params)
        case "resources/list" where !resources.isEmpty:
            await respond(id, ["resources": .array(resources.map(\.listing))])
        case "resources/templates/list" where !resources.isEmpty:
            await respond(id, ["resourceTemplates": .array([])])
        case "resources/read" where !resources.isEmpty:
            await read(id, params)
        default:
            await fail(id, .methodNotFound, "\(method) isn't a method of this server")
        }
    }

    private func initialize(_ id: JSONValue, _ params: JSONValue?) async {
        guard !isInitialized else { return await fail(id, .invalidRequest, "initialize was already received") }
        guard case .object(let params) = params, case .string(let requested) = params["protocolVersion"] else {
            return await fail(id, .invalidParams, "protocolVersion: expected a string")
        }
        isInitialized = true
        if case .object(let info) = params["clientInfo"], case .string(let name) = info["name"] { client = MCPClient(name: name) }
        let waits = client != .claudeDesktop
        let settings: AgentSettings
        do throws(CLIError) {
            settings = try CLI.readSettings(besides: environment.stateFile)
        } catch {
            environment.log("\(Self.clause(error)); using the default settings")
            settings = .defaults
        }
        var groups = MCPToolGroup.listed(by: settings)
        if !waits { groups.remove(.push) }
        let modeTools = await repositoryTools()
        let versionNotes = modeTools?.on.contains("versionNotes") == true
        tools.removeAll { tool in
            !groups.contains(tool.group) || !waits && MCPTool.waitTools.contains(tool.name) || !versionNotes && tool.name == MCPTool.keepNotes.name
        }
        if !groups.contains(.selection) { resources = [] }
        isPushing = groups.contains(.push)
        var capabilities: [String: JSONValue] = ["tools": .object([:])]
        if !resources.isEmpty { capabilities["resources"] = .object([:]) }
        if isPushing { capabilities["experimental"] = .object(["claude/channel": .object([:])]) }
        let sessionInstructions = client == .claudeCode ? [] : modeTools.map(CLI.sessionInstructions) ?? []
        await respond(id, [
            "protocolVersion": .string(Self.protocolVersions.contains(requested) ? requested : Self.protocolVersions[0]),
            "capabilities": .object(capabilities),
            "serverInfo": .object(["name": .string("heres"), "title": .string("Heres"), "version": .string(environment.version)]),
            "instructions": .string(CLI.mcpInstructions(groups: groups, links: settings.links, sessionInstructions: sessionInstructions, waits: waits)),
        ])
    }

    private func repositoryTools() async -> ResolvedTools? {
        let commonDir: String?
        do throws(GitError) {
            commonDir = try await CLI.commonDir(of: environment.defaultFolder)
        } catch {
            environment.log("\(Self.clause(CLIError(error))), so the session instructions and keep_notes are left out")
            return nil
        }
        return CLI.tools(ofRepository: commonDir, besides: environment.stateFile) { environment.log($0.message) }
    }

    private func call(_ id: JSONValue, _ params: JSONValue?) async {
        guard case .object(let params) = params else { return await fail(id, .invalidParams, "params: expected an object") }
        guard case .string(let name) = params["name"] else { return await fail(id, .invalidParams, "name: expected a tool's name") }
        guard let tool = tools.first(where: { $0.name == name }) else { return await fail(id, .invalidParams, "\(name) isn't a tool of this server") }
        let arguments: [String: JSONValue]
        switch params["arguments"] {
        case nil, .null: arguments = [:]
        case .object(let object): arguments = object
        default: return await fail(id, .invalidParams, "arguments: expected an object")
        }
        guard awaitingResponse[id] == nil else { return await fail(id, .invalidRequest, "id: already used by a running call") }

        let call = nextCall
        let token = params["_meta"].flatMap(Self.progressToken)
        let context = MCPCallContext(environment: environment, client: client) { progress, total, message in
            await self.progress(call, id: id, token: token, progress, total: total, message: message)
        }
        nextCall += 1
        awaitingResponse[id] = call
        calls[call] = Task {
            let outcome = await tool.call(arguments, context)
            await complete(call, id: id, outcome)
        }
    }

    // dropped once the call's response is written or the call is cancelled
    private func progress(_ call: Int, id: JSONValue, token: JSONValue?, _ progress: Double, total: Double?, message: String?) async {
        guard let token, awaitingResponse[id] == call, calls[call]?.isCancelled == false else { return }
        var params: [String: JSONValue] = ["progressToken": token, "progress": .number(progress)]
        params["total"] = total.map(JSONValue.number)
        params["message"] = message.map(JSONValue.string)
        await send(["method": .string("notifications/progress"), "params": .object(params)])
    }

    private func read(_ id: JSONValue, _ params: JSONValue?) async {
        guard case .object(let params) = params, case .string(let uri) = params["uri"] else { return await fail(id, .invalidParams, "uri: expected a string") }
        guard let resource = resources.first(where: { $0.uri == uri }) else {
            return await fail(id, .resourceNotFound, "Resource not found", data: .object(["uri": .string(uri)]))
        }
        do throws(CLIError) {
            let text = try await resource.read(environment)
            await respond(id, ["contents": .array([.object(["uri": .string(uri), "mimeType": .string(resource.mimeType), "text": .string(text)])])])
        } catch {
            await fail(id, .internalError, error.message)
        }
    }

    private func complete(_ call: Int, id: JSONValue, _ outcome: MCPCallOutcome) async {
        calls[call] = nil
        guard awaitingResponse[id] == call else { return }
        awaitingResponse[id] = nil
        guard case .result(let content, let isError) = outcome else { return }
        var result: [String: JSONValue] = ["content": .array(content.map(\.block))]
        if isError { result["isError"] = .bool(true) }
        await respond(id, result)
    }

    private func respond(_ id: JSONValue, _ result: [String: JSONValue]) async {
        await send(["id": id, "result": .object(result)])
    }

    private func fail(_ id: JSONValue, _ code: ErrorCode, _ message: String, data: JSONValue? = nil) async {
        var error: [String: JSONValue] = ["code": .number(Double(code.rawValue)), "message": .string(message)]
        error["data"] = data
        await send(["id": id, "error": .object(error)])
    }

    private func send(_ message: [String: JSONValue]) async {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var message = message
        message["jsonrpc"] = .string("2.0")
        do {
            var data = try encoder.encode(JSONValue.object(message))
            data.append(0x0A)
            await write(data)
        } catch {
            environment.log("a message couldn't be written as JSON: \(error.localizedDescription)")
        }
    }

    private static func progressToken(_ meta: JSONValue) -> JSONValue? {
        guard case .object(let meta) = meta, let token = meta["progressToken"] else { return nil }
        return isValidID(token) ? token : nil
    }

    private static func isValidID(_ id: JSONValue) -> Bool {
        switch id {
        case .string: true
        case .number(let number): Int(exactly: number) != nil
        default: false
        }
    }

    private static func clause(_ error: CLIError) -> String {
        error.message.hasSuffix(".") ? String(error.message.dropLast()) : error.message
    }

    private enum ErrorCode: Int {
        case parse = -32700, invalidRequest = -32600, methodNotFound = -32601, invalidParams = -32602, internalError = -32603
        case resourceNotFound = -32002
    }
}

extension MCPContent {
    fileprivate var block: JSONValue {
        switch self {
        case .text(let text): .object(["type": .string("text"), "text": .string(text)])
        case .image(let data, let mimeType): .object(["type": .string("image"), "data": .string(data.base64EncodedString()), "mimeType": .string(mimeType)])
        }
    }
}

// writes run one at a time, so whole messages never interleave
private actor StandardOutput {
    func write(_ data: Data) {
        do {
            try FileHandle.standardOutput.write(contentsOf: data)
        } catch {
            FileHandle.standardError.write(Data("heres mcp: stdout can't be written: \(error.localizedDescription)\n".utf8))
        }
    }
}

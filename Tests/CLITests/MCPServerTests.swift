import Foundation
import GitCore
import RepoBuilder
import Testing
@testable import heres_cli

@Suite struct MCPFramerTests {
    @Test func linesSplitAtLFOnlyKeepingARawU2028InAString() {
        let first = "{\"text\":\"one\u{2028}two\u{2029}three\u{85}\"}"

        #expect(frame(first + "\n{\"id\":2}\n") == [.message(Data(first.utf8)), .message(Data(#"{"id":2}"#.utf8))])
    }

    @Test func aCRBeforeTheLFIsDropped() {
        #expect(frame("{\"id\":1}\r\n") == [.message(Data(#"{"id":1}"#.utf8))])
    }

    @Test func blankLinesAreSkipped() {
        #expect(frame("\n\r\n{\"id\":1}\n\n") == [.message(Data(#"{"id":1}"#.utf8))])
    }

    @Test func aFinalLineWithoutLFIsReadAtTheEnd() {
        #expect(frame("{\"id\":1}\n{\"id\":2}") == [.message(Data(#"{"id":1}"#.utf8)), .message(Data(#"{"id":2}"#.utf8))])
    }

    @Test func aLineOver2MiBIsTooLongAndTheNextLineIsStillRead() {
        let long = String(repeating: "x", count: 2 * 1024 * 1024 + 1), limit = String(repeating: "y", count: 2 * 1024 * 1024)

        #expect(frame(long + "\n{\"id\":1}\n" + limit + "\n") == [.tooLong, .message(Data(#"{"id":1}"#.utf8)), .message(Data(limit.utf8))])
    }

    @Test func aTooLongFinalLineWithoutLFIsTooLong() {
        #expect(frame(String(repeating: "x", count: 2 * 1024 * 1024 + 1)) == [.tooLong])
    }
}

private func frame(_ input: String) -> [FramedLine] {
    var framer = MCPFramer(), lines: [FramedLine] = []
    for byte in input.utf8 { if let line = framer.append(byte) { lines.append(line) } }
    if let line = framer.finish() { lines.append(line) }
    return lines
}

@Suite struct MCPServerTests {
    @Test func eachMessageIsCompactJSONWithSortedKeysOnOneLine() async throws {
        let client = Client()

        await client.send(#"{"jsonrpc": "2.0", "id": 7, "method": "ping"}"#)

        #expect(try await client.end() == [#"{"id":7,"jsonrpc":"2.0","result":{}}"# + "\n"])
    }

    @Test(arguments: [
        (#"{"id": 1, "method": "#, -32700), (#"{"id": 1}{"id": 2}"#, -32700),
        (#"[{"jsonrpc": "2.0", "id": 1, "method": "ping"}]"#, -32600), (#""ping""#, -32600), (#"{"id": 1}"#, -32600),
        (#"{"id": 1, "method": 5}"#, -32600), (#"{"id": 1.5, "method": "ping"}"#, -32600), (#"{"id": true, "method": "ping"}"#, -32600),
        (#"{"id": null, "method": "ping"}"#, -32600), (#"{"id": [1], "method": "ping"}"#, -32600),
    ])
    func aMalformedMessageGetsAnErrorWithANullID(line: String, code: Int) async throws {
        let client = Client()

        await client.send(line)

        #expect(try await client.answers() == [error(.null, code)])
    }

    @Test func aBatchIsRefusedByName() async throws {
        let client = Client()

        await client.send(#"[{"jsonrpc": "2.0", "id": 1, "method": "ping"}]"#)

        #expect(try await client.end().map(parse).first?.error?["message"] == .string("batches aren't supported"))
    }

    @Test func aTooLongLineGetsAParseErrorWithANullID() async throws {
        let client = Client()

        await client.server.receive(.tooLong)

        #expect(try await client.answers() == [error(.null, -32700)])
    }

    @Test(arguments: [
        #"{"jsonrpc": "2.0", "id": 4, "result": {}}"#, #"{"jsonrpc": "2.0", "id": 4, "error": {"code": -1, "message": "no"}}"#,
        #"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#, #"{"jsonrpc": "2.0", "method": "notifications/progress", "params": {}}"#,
        #"{"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 99}}"#,
    ])
    func responsesAndNotificationsGetNoAnswer(line: String) async throws {
        let client = Client()

        await client.send(line)

        #expect(try await client.end().isEmpty)
    }

    @Test func pingAndServerDiscoverAreAnsweredBeforeInitialize() async throws {
        let client = Client()

        await client.request(1, "ping")
        await client.request(2, "server/discover")

        #expect(try await client.answers() == [result(1, [:]), error(2, -32601)])
    }

    @Test(arguments: ["tools/list", "tools/call", "resources/list", "unknown/method"])
    func anyOtherRequestBeforeInitializeIsRefused(method: String) async throws {
        let client = Client()

        await client.request(1, method)

        let answer = try await client.end().map(parse)
        #expect(answer.map(withoutErrorMessage) == [error(1, -32600)])
        #expect(answer.first?.error?["message"] == .string("send initialize first"))
    }

    @Test func initializeDescribesTheServerAndItsToolsAndChannelCapabilities() async throws {
        let client = Client()

        await client.request(1, "initialize", ["protocolVersion": "2025-11-25", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"]])

        let answer = try #require(try await client.end().map(parse).first?.result)
        #expect(answer["protocolVersion"] == .string("2025-11-25"))
        #expect(answer["capabilities"] == ["tools": [:], "experimental": ["claude/channel": [:]]])
        #expect(answer["serverInfo"] == .object(["name": .string("heres"), "title": .string("Heres"), "version": .string("1.2.3")]))
        guard case .string(let instructions) = answer["instructions"] else { Issue.record("instructions aren't a string"); return }
        #expect(instructions.contains("`link`"))
    }

    @Test(arguments: [("2025-06-18", "2025-06-18"), ("2025-11-25", "2025-11-25"), ("2026-07-28", "2025-11-25"), ("2024-11-05", "2025-11-25")])
    func initializeAnswersTheClientsRevisionWhenSupportedElse20251125(requested: String, answered: String) async throws {
        let client = Client()

        await client.request(1, "initialize", ["protocolVersion": .string(requested)])

        #expect(try await client.end().map(parse).first?.result?["protocolVersion"] == .string(answered))
    }

    @Test(arguments: [JSONValue.object([:]), .object(["protocolVersion": .number(20251125)]), .array([])])
    func initializeWithoutAStringProtocolVersionIsInvalidParams(params: JSONValue) async throws {
        let client = Client()

        await client.request(1, "initialize", params)
        await client.request(2, "tools/list")

        #expect(try await client.answers() == [error(1, -32602), error(2, -32600)])
    }

    @Test func aSecondInitializeIsRefused() async throws {
        let client = try await Client.initialized()

        await client.request(2, "initialize", ["protocolVersion": "2025-11-25"])

        #expect(try await client.answers() == [error(2, -32600)])
    }

    @Test func aStringIDIsEchoed() async throws {
        let client = try await Client.initialized()

        await client.request("a-1", "ping")

        #expect(try await client.answers() == [result("a-1", [:])])
    }

    @Test func toolsListListsTheToolsInOrderWithTheirSchemas() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/list")

        let answer = try #require(try await client.end().map(parse).first?.result)
        guard case .array(let tools) = answer["tools"] else { Issue.record("tools isn't an array"); return }
        #expect(tools.map { $0["name"] } == [.string("now"), .string("failing"), .string("waiting"), .string("stopping"), .string("echo")])
        #expect(tools.first == .object([
            "name": "now", "title": "Now", "description": "Answers at once.", "inputSchema": .object(["type": "object", "additionalProperties": false]),
            "annotations": .object(["readOnlyHint": true]),
        ]))
        #expect(answer["nextCursor"] == nil)
    }

    @Test func toolsCallReturnsTheToolsTextAndMarksAFailure() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", ["name": "now", "arguments": [:]])
        await client.request(3, "tools/call", ["name": "failing"])

        #expect(try await client.answers() == [
            result(2, ["content": .array([.object(["type": "text", "text": "done"])])]),
            result(3, ["content": .array([.object(["type": "text", "text": "broken"])]), "isError": true]),
        ])
    }

    @Test(arguments: [
        JSONValue.object(["name": "echo", "arguments": .object(["a": 1])]), .object(["name": "echo"]), .object(["name": "echo", "arguments": .null]),
    ])
    func toolsCallHandsTheArgumentsOverAndAMissingOneAsAnEmptyObject(params: JSONValue) async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", params)

        let expected = params["arguments"].flatMap { $0 == .null ? nil : $0 } ?? .object([:])
        #expect(try await client.end().map(parse).first?.result?["content"] == .array([.object(["type": "text", "text": .string(encode(expected))])]))
    }

    @Test(arguments: [
        JSONValue.object([:]), .object(["name": 3]), .object(["name": "missing"]), .object(["name": "now", "arguments": .array([])]),
        .object(["name": "now", "arguments": "a=1"]), .array([]),
    ])
    func toolsCallWithoutAKnownToolOrObjectArgumentsIsInvalidParams(params: JSONValue) async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", params)

        #expect(try await client.answers() == [error(2, -32602)])
    }

    @Test(arguments: ["server/discover", "resources/read", "prompts/list", "tools/unknown"])
    func anUnknownMethodAfterInitializeIsNotFound(method: String) async throws {
        let client = try await Client.initialized()

        await client.request(2, method)

        #expect(try await client.answers() == [error(2, -32601)])
    }

    @Test func aWaitingCallDoesntHoldUpALaterCallsResponse() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", ["name": "waiting"])
        await client.request(3, "tools/call", ["name": "now"])

        #expect(try await client.next()?["id"] == .number(3))
        #expect(try await client.end().isEmpty)
    }

    @Test func aCancelledCallGetsNoResponseEvenWhenItFinishes() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", ["name": "stopping"])
        await client.send(#"{"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 2, "reason": "user"}}"#)
        await client.request(3, "ping")

        #expect(try await client.answers() == [result(3, [:])])
    }

    @Test func anIDInUseByARunningCallIsRefused() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", ["name": "waiting"])
        await client.request(2, "tools/call", ["name": "now"])

        #expect(try await client.answers() == [error(2, -32600)])
    }

    @Test func theEndOfInputCancelsCallsAnsweringOnlyThoseThatFinish() async throws {
        let client = try await Client.initialized()

        await client.request(2, "tools/call", ["name": "waiting"])
        await client.request(3, "tools/call", ["name": "stopping"])

        #expect(try await client.answers() == [result(3, ["content": .array([.object(["type": "text", "text": "stopped"])])])])
    }
}

@Suite struct MCPServerWaitTests {
    @Test func withAProgressTokenIncreasingProgressPrecedesAWaitsResponseAndNoneFollowsIt() async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = try await Client.initialized(tools: [MCPTool.waitForSelection], environment: stateEnvironment(state))

            await client.request(2, "tools/call", ["name": "wait_for_selection", "arguments": ["timeout": 1], "_meta": ["progressToken": "wait-1"]])

            var notices: [JSONValue] = [], message = try await client.next()
            while let notice = message, notice["id"] == nil {
                notices.append(notice)
                message = try await client.next()
            }
            #expect(message?["id"] == 2)
            #expect(notices.count >= 2)
            #expect(notices.allSatisfy { notice in
                notice["method"] == "notifications/progress" && notice["params"]?["progressToken"] == "wait-1" && notice["params"]?["total"] == 1
                    && notice["params"]?["message"] == "Waiting for the user to press Send in Heres"
            })
            let progress = notices.compactMap { notice -> Double? in
                guard case .number(let seconds) = notice["params"]?["progress"] else { return nil }
                return seconds
            }
            #expect(progress.count == notices.count && zip(progress, progress.dropFirst()).allSatisfy(<))
            try await Task.sleep(for: .milliseconds(200))
            #expect(try await client.end().isEmpty)
        }
    }

    @Test func withoutAProgressTokenAWaitsResponseIsItsOnlyMessage() async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = try await Client.initialized(tools: [MCPTool.waitForSelection], environment: stateEnvironment(state))

            await client.request(2, "tools/call", ["name": "wait_for_selection", "arguments": ["timeout": 1]])

            #expect(try await client.next()?["id"] == 2)
            #expect(try await client.end().isEmpty)
        }
    }

    @Test func aCancelledWaitGetsNoResponseAndLeavesASendWrittenAfterwards() async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = try await Client.initialized(tools: [MCPTool.waitForSelection], environment: stateEnvironment(state))
            await client.request(2, "tools/call", ["name": "wait_for_selection", "_meta": ["progressToken": 7]])
            #expect(try await client.next()?["method"] == "notifications/progress")

            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 2}}"#)
            try state.write([WindowSelection(repo: "/tmp/one", report: .empty, sent: sentSelection)])

            #expect(try await client.end().map(parse).allSatisfy { $0["id"] == nil })
            #expect(try CLI.takeSend(sentSelection.id, folder: state.delivered) == true)
        }
    }

    @Test func theEndOfInputEndsARunningWaitWithoutAResponseOrATake() async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = try await Client.initialized(tools: [MCPTool.waitForSelection], environment: stateEnvironment(state))
            await client.request(2, "tools/call", ["name": "wait_for_selection", "_meta": ["progressToken": 7]])
            #expect(try await client.next()?["method"] == "notifications/progress")

            let rest = try await client.end()
            try state.write([WindowSelection(repo: "/tmp/one", report: .empty, sent: sentSelection)])

            #expect(try rest.map(parse).allSatisfy { $0["id"] == nil })
            #expect(try CLI.takeSend(sentSelection.id, folder: state.delivered) == true)
        }
    }
}

@Suite struct MCPResourceTests {
    @Test func initializeDeclaresTheResourcesCapability() async throws {
        let client = Client(resources: [.selection])

        await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])

        #expect(try await client.end().map(parse).first?.result?["capabilities"] == ["tools": [:], "resources": [:], "experimental": ["claude/channel": [:]]])
    }

    @Test func resourcesListListsTheSelection() async throws {
        let client = try await Client.initialized(resources: [.selection])

        await client.request(2, "resources/list")

        #expect(try await client.answers() == [result(2, ["resources": .array([[
            "uri": "heres://selection", "name": "selection", "title": "Selection in Heres", "description": .string(MCPResource.selection.description),
            "mimeType": "application/json",
        ]])])])
    }

    @Test func readingTheSelectionReturnsReadSelectionsTextAsJSON() async throws {
        try await withStateFolder { state in
            try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty)])
            let environment = stateEnvironment(state)
            let client = try await Client.initialized(resources: [.selection], environment: environment)

            await client.request(2, "resources/read", ["uri": "heres://selection"])

            let selection = await MCPTool.readSelection.call([:], MCPCallContext(environment: environment, client: .other, progress: { _, _, _ in }))
            guard case .result(let content, false) = selection, case .text(let text)? = content.first else {
                Issue.record("read_selection failed: \(selection)")
                return
            }
            #expect(try await client.answers() == [
                result(2, ["contents": .array([["uri": "heres://selection", "mimeType": "application/json", "text": .string(text)]])]),
            ])
        }
    }

    @Test func aFailedReadIsAnInternalErrorWithItsMessage() async throws {
        let client = try await Client.initialized(resources: [.selection])

        await client.request(2, "resources/read", ["uri": "heres://selection"])

        #expect(try await client.end().map(parse) == [["jsonrpc": "2.0", "id": 2, "error": ["code": -32603, "message": "Heres isn't running."]]])
    }

    @Test func anotherURIIsNotFoundNamingIt() async throws {
        let client = try await Client.initialized(resources: [.selection])

        await client.request(2, "resources/read", ["uri": "heres://commit"])

        #expect(try await client.end().map(parse) == [
            ["jsonrpc": "2.0", "id": 2, "error": ["code": -32002, "message": "Resource not found", "data": ["uri": "heres://commit"]]],
        ])
    }

    @Test(arguments: [JSONValue.object([:]), ["uri": 5], .array([])])
    func aReadWithoutAStringURIIsInvalidParams(params: JSONValue) async throws {
        let client = try await Client.initialized(resources: [.selection])

        await client.request(2, "resources/read", params)

        #expect(try await client.answers() == [error(2, -32602)])
    }

    @Test func resourceTemplatesListIsEmpty() async throws {
        let client = try await Client.initialized(resources: [.selection])

        await client.request(2, "resources/templates/list")

        #expect(try await client.answers() == [result(2, ["resourceTemplates": .array([])])])
    }

    @Test(arguments: ["resources/list", "resources/read", "resources/templates/list"])
    func resourceRequestsBeforeInitializeAreRefused(method: String) async throws {
        let client = Client(resources: [.selection])

        await client.request(1, method, ["uri": "heres://selection"])

        #expect(try await client.answers() == [error(1, -32600)])
    }
}

@Suite struct MCPServerPushTests {
    @Test func noNoticeIsWrittenBeforeNotificationsInitialized() async throws {
        try await withPushRepo { root, state in
            let client = try await Client.initialized(environment: pushEnvironment(root, state))

            try state.write([pushWindow(root)])
            try await Task.sleep(for: .milliseconds(300))

            #expect(try await client.end().isEmpty)
        }
    }

    @Test func aSendWrittenAfterNotificationsInitializedGivesOneChannelNotification() async throws {
        try await withPushRepo { root, state in
            let client = try await Client.initialized(environment: pushEnvironment(root, state))
            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#)

            let window = pushWindow(root)
            try state.write([window])

            let id = try #require(window.sent?.id)
            let notice = ChannelNotice(kind: .selection, id: id, repo: root.path, comments: nil)
            #expect(try await client.next() == ["jsonrpc": "2.0", "method": "notifications/claude/channel", "params": notice.params])
            try await Task.sleep(for: .milliseconds(300))
            #expect(try await client.end().isEmpty)
            #expect(try CLI.takeSend(id, folder: state.delivered) == true)
        }
    }

    @Test func noNoticeIsWrittenAfterTheEndOfInput() async throws {
        try await withPushRepo { root, state in
            let client = try await Client.initialized(environment: pushEnvironment(root, state))
            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#)
            try await Task.sleep(for: .milliseconds(300))

            #expect(try await client.end().isEmpty)
            try state.write([pushWindow(root)])
            try await Task.sleep(for: .milliseconds(300))

            #expect(try await client.next() == nil)
        }
    }

    @Test func aDefaultFolderOutsideARepositoryWritesNoNotices() async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = try await Client.initialized(environment: pushEnvironment(state.folder, state))
            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#)

            try state.write([pushWindow(state.folder)])
            try await Task.sleep(for: .milliseconds(300))

            #expect(try await client.end().isEmpty)
        }
    }
}

@Suite struct MCPServerSettingsTests {
    @Test(arguments: [
        ("mcpPlaceTools", MCPToolGroup.places, ["open", "link", "show_notes"]),
        ("mcpSelectionTools", .selection, ["read_selection", "wait_for_selection"]),
        ("mcpReviewTools", .reviews, ["read_reviews", "read_screenshot", "wait_for_review", "reply_to_review"]),
        ("mcpWorktreeTools", .worktrees, ["read_worktrees"]),
        ("mcpPush", .push, ["take_send"]),
    ])
    func eachSwitchOffUnlistsItsToolsAndInstructionsAndRefusesTheirCalls(key: String, group: MCPToolGroup, names: [String]) async throws {
        try await withStateFolder { state in
            try state.writeSettings(#"{"version":1,"\#(key)":false}"#)
            let client = Client(tools: MCPTool.all, environment: stateEnvironment(state))
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])
            let instructions = try await client.next()?.result?["instructions"]

            await client.request(2, "tools/list")
            let listed = try await client.next()?.result?["tools"]
            for (index, name) in names.enumerated() { await client.request(.number(Double(3 + index)), "tools/call", ["name": .string(name)]) }

            let others = allToolNames.filter { !names.contains($0) }
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases).subtracting([group]), links: true)))
            #expect(toolNames(listed) == others)
            #expect(try await client.answers() == names.indices.map { error(.number(Double(3 + $0)), -32602) })
        }
    }

    @Test func withLinksOffTheInstructionsCiteLinksOnRequest() async throws {
        try await withStateFolder { state in
            try state.writeSettings(#"{"version":1,"links":false}"#)
            let client = Client(tools: MCPTool.all, environment: stateEnvironment(state))

            await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])

            let instructions = try await client.end().map(parse).first?.result?["instructions"]
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: false)))
        }
    }

    @Test func withTheSelectionGroupOffThereIsNoResourcesCapabilityAndResourceRequestsAreNotFound() async throws {
        try await withStateFolder { state in
            try state.writeSettings(#"{"version":1,"mcpSelectionTools":false}"#)
            let client = Client(tools: MCPTool.all, resources: [.selection], environment: stateEnvironment(state))
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])
            let capabilities = try await client.next()?.result?["capabilities"]

            await client.request(2, "resources/read", ["uri": "heres://selection"])
            await client.request(3, "resources/list")

            #expect(capabilities == ["tools": [:], "experimental": ["claude/channel": [:]]])
            #expect(try await client.answers() == [error(2, -32601), error(3, -32601)])
        }
    }

    @Test func withPushOffThereIsNoChannelCapabilityAndASendGivesNoNotice() async throws {
        try await withPushRepo { root, state in
            try state.writeSettings(#"{"version":1,"mcpPush":false}"#)
            let client = Client(tools: MCPTool.all, resources: [.selection], environment: pushEnvironment(root, state))
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])
            let capabilities = try await client.next()?.result?["capabilities"]
            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#)

            let window = pushWindow(root)
            try state.write([window])
            try await Task.sleep(for: .milliseconds(300))

            #expect(capabilities == ["tools": [:], "resources": [:]])
            #expect(try await client.end().isEmpty)
            #expect(try CLI.takeSend(try #require(window.sent?.id), folder: state.delivered) == true)
        }
    }

    @Test func anUnreadableFileListsEveryToolAndLogsOneLine() async throws {
        try await withStateFolder { state in
            try state.writeSettings(#"{"version":1,"sizeLimit":7}"#)
            let logs = Recorded<String>()
            var environment = stateEnvironment(state)
            environment.log = { logs.append($0) }
            let client = Client(tools: MCPTool.all, resources: [.selection], environment: environment)
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])
            let answer = try await client.next()?.result

            await client.request(2, "tools/list")

            let path = AgentSettings.fileURL(besides: state.file).path
            #expect(answer?["capabilities"] == ["tools": [:], "resources": [:], "experimental": ["claude/channel": [:]]])
            #expect(answer?["instructions"] == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
            #expect(toolNames(try await client.end().map(parse).first?.result?["tools"]) == allToolNames)
            #expect(logs.items == ["Invalid sizeLimit in \(path): expected 25000, 12000 or 6000; using the default settings"])
        }
    }

    @Test(arguments: [["name": "cursor", "version": "1"], nil] as [JSONValue?])
    func anotherClientOrOneWithoutClientInfoGetsBothSessionInstructionsInOrderInAProductRepository(clientInfo: JSONValue?) async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let instructions = try await initializeInstructions(pushEnvironment(root, state), clientInfo: clientInfo)

            let session = [CLI.taskCommitsSessionInstruction, CLI.versionNotesSessionInstruction]
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true, sessionInstructions: session)))
        }
    }

    @Test func withOnlyVersionNotesOnAnotherClientGetsItsInstructionAlone() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"product","tools":{"product":{"taskCommits":false}}}"#)

            let instructions = try await initializeInstructions(pushEnvironment(root, state), clientInfo: ["name": "cursor", "version": "1"])

            let session = [CLI.versionNotesSessionInstruction]
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true, sessionInstructions: session)))
        }
    }

    @Test func claudeCodeGetsTheInstructionsWithoutTaskCommitsInAProductRepository() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let instructions = try await initializeInstructions(pushEnvironment(root, state), clientInfo: ["name": "claude-code", "version": "2.1.341"])

            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
        }
    }

    @Test func aRepositoryInEngineeringModeGetsTheInstructionsWithoutTaskCommits() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"engineering"}"#)

            let instructions = try await initializeInstructions(pushEnvironment(root, state), clientInfo: ["name": "cursor", "version": "1"])

            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
        }
    }

    @Test func aDefaultFolderOutsideARepositoryGetsTheInstructionsWithoutTaskCommits() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let instructions = try await initializeInstructions(stateEnvironment(state), clientInfo: ["name": "cursor", "version": "1"])

            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
        }
    }

    @Test func anUnreadableModesFileGivesTheInstructionsWithoutTaskCommitsAndLogsTheFailure() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)
            let logs = Recorded<String>()
            var environment = pushEnvironment(root, state)
            environment.log = { logs.append($0) }

            let instructions = try await initializeInstructions(environment, clientInfo: ["name": "cursor", "version": "1"])

            let path = ModeSettings.fileURL(besides: state.file).path
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
            #expect(logs.items == [
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits, Plain replies and Version notes are off until it's fixed.",
            ])
        }
    }

    @Test(arguments: [["name": "claude-code", "version": "2.1.341"], ["name": "cursor", "version": "1"]] as [JSONValue])
    func aProductRepositoryListsKeepNotesAfterShowNotesForEveryClient(clientInfo: JSONValue) async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let listed = try await initialized(pushEnvironment(root, state), clientInfo: clientInfo).tools

            #expect(listed == ["open", "link", "show_notes", "keep_notes"] + allToolNames.dropFirst(3))
        }
    }

    @Test(arguments: [
        #"{"version":1,"defaultMode":"engineering"}"#, #"{"version":1,"defaultMode":"product","tools":{"product":{"versionNotes":false}}}"#,
    ])
    func withoutVersionNotesInTheRepositorysModeKeepNotesIsntListedAndACallIsRefused(modes: String) async throws {
        try await withPushRepo { root, state in
            try state.writeModes(modes)
            let client = Client(tools: MCPTool.all, environment: pushEnvironment(root, state))
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25", "clientInfo": ["name": "cursor", "version": "1"]])
            _ = try await client.next()

            await client.request(2, "tools/list")
            let listed = try await client.next()?.result?["tools"]
            await client.request(3, "tools/call", ["name": "keep_notes", "arguments": ["notes": .array([["commit": "HEAD", "text": "t"]])]])

            #expect(toolNames(listed) == allToolNames)
            #expect(try await client.answers() == [error(3, -32602)])
        }
    }

    @Test func withPlaceToolsOffAProductRepositoryListsNeitherThemNorKeepNotes() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)
            try state.writeSettings(#"{"version":1,"mcpPlaceTools":false}"#)

            let listed = try await initialized(pushEnvironment(root, state), clientInfo: ["name": "claude-code", "version": "2.1.341"]).tools

            #expect(listed == Array(allToolNames.dropFirst(3)))
        }
    }

    @Test func aDefaultFolderOutsideARepositoryDoesntListKeepNotes() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            let listed = try await initialized(stateEnvironment(state), clientInfo: ["name": "claude-code", "version": "2.1.341"]).tools

            #expect(listed == allToolNames)
        }
    }

    @Test func anUnreadableModesFileLeavesKeepNotesOutAndIsLoggedOnceForClaudeCode() async throws {
        try await withPushRepo { root, state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)
            let logs = Recorded<String>()
            var environment = pushEnvironment(root, state)
            environment.log = { logs.append($0) }

            let (instructions, listed) = try await initialized(environment, clientInfo: ["name": "claude-code", "version": "2.1.341"])

            let path = ModeSettings.fileURL(besides: state.file).path
            #expect(listed == allToolNames)
            #expect(instructions == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
            #expect(logs.items == [
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits, Plain replies and Version notes are off until it's fixed.",
            ])
        }
    }

    @Test(arguments: ["claude-ai", "local-agent-mode-Heres"])
    func claudesDesktopAppGetsNeitherWaitToolNorPushNorChannelAndInstructionsWithoutThem(name: String) async throws {
        try await withPushRepo { root, state in
            let client = Client(tools: MCPTool.all, resources: [.selection], environment: pushEnvironment(root, state))
            await client.request(1, "initialize", ["protocolVersion": "2025-11-25", "clientInfo": ["name": .string(name), "version": "1.0.0"]])
            let answer = try await client.next()?.result
            await client.send(#"{"jsonrpc": "2.0", "method": "notifications/initialized"}"#)

            await client.request(2, "tools/list")
            let listed = try await client.next()?.result?["tools"]
            let window = pushWindow(root)
            try state.write([window])
            try await Task.sleep(for: .milliseconds(300))

            let groups = Set(MCPToolGroup.allCases).subtracting([.push])
            #expect(toolNames(listed) == allToolNames.filter { !["wait_for_selection", "wait_for_review", "take_send"].contains($0) })
            #expect(answer?["capabilities"] == ["tools": [:], "resources": [:]])
            #expect(answer?["instructions"] == .string(CLI.mcpInstructions(groups: groups, links: true, waits: false)))
            guard case .string(let instructions) = answer?["instructions"] else { Issue.record("instructions aren't a string"); return }
            #expect(!instructions.contains("wait_for") && !instructions.contains("<channel>") && !instructions.contains("take_send"))
            #expect(try await client.end().isEmpty)
            #expect(try CLI.takeSend(try #require(window.sent?.id), folder: state.delivered) == true)
        }
    }

    @Test(arguments: [["name": "claude-code", "version": "2.1.341"], nil] as [JSONValue?])
    func claudeCodeAndAClientWithoutClientInfoGetEveryToolTheChannelAndTheInstructionsWithWaits(clientInfo: JSONValue?) async throws {
        try await withStateFolder { state in
            try state.write([])
            let client = Client(tools: MCPTool.all, resources: [.selection], environment: stateEnvironment(state))
            var params: [String: JSONValue] = ["protocolVersion": "2025-11-25"]
            params["clientInfo"] = clientInfo
            await client.request(1, "initialize", .object(params))
            let answer = try await client.next()?.result

            await client.request(2, "tools/list")

            #expect(toolNames(try await client.end().map(parse).first?.result?["tools"]) == allToolNames)
            #expect(answer?["capabilities"] == ["tools": [:], "resources": [:], "experimental": ["claude/channel": [:]]])
            #expect(answer?["instructions"] == .string(CLI.mcpInstructions(groups: Set(MCPToolGroup.allCases), links: true)))
            guard case .string(let instructions) = answer?["instructions"] else { Issue.record("instructions aren't a string"); return }
            #expect(["`wait_for_selection`", "`wait_for_review`", "<channel>"].allSatisfy(instructions.contains))
        }
    }

    @Test func readScreenshotsResultIsTextThenAnImageBlockWhoseDataIsTheJPEG() async throws {
        try await withScreenshot(png(noise: 0)) { shot in
            let client = try await Client.initialized(tools: [MCPTool.readScreenshot], environment: stateEnvironment(shot.state))

            await client.request(2, "tools/call", ["name": "read_screenshot", "arguments": ["review": .string(shot.review.uuidString), "comment": 1]])

            let content = try await client.end().map(parse).first?.result?["content"]
            guard case .array(let blocks) = content, blocks.count == 2, case .string(let data) = blocks[1]["data"] else {
                Issue.record("expected a text and an image block, got \(String(describing: content))")
                return
            }
            let jpeg = try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)
            #expect(blocks[0] == ["type": "text", "text": "Comment 1's screenshot:"])
            #expect(blocks[1]["type"] == "image" && blocks[1]["mimeType"] == "image/jpeg")
            #expect(Data(base64Encoded: data) == jpeg)
        }
    }

    @Test func aChangeToTheFileAfterInitializeLeavesTheToolsListed() async throws {
        try await withStateFolder { state in
            let client = try await Client.initialized(tools: MCPTool.all, environment: stateEnvironment(state))

            try state.writeSettings(#"{"version":1,"mcpReviewTools":false,"mcpPlaceTools":false}"#)
            await client.request(2, "tools/list")

            #expect(toolNames(try await client.end().map(parse).first?.result?["tools"]) == allToolNames)
        }
    }
}

private let allToolNames = [
    "open", "link", "show_notes", "read_selection", "wait_for_selection", "read_reviews", "read_screenshot", "wait_for_review", "reply_to_review",
    "read_worktrees", "take_send",
]

private func toolNames(_ tools: JSONValue?) -> [String]? {
    guard case .array(let tools) = tools else { return nil }
    return tools.map { tool in
        guard case .string(let name) = tool["name"] else { return "" }
        return name
    }
}

extension StateFolder {
    fileprivate func writeSettings(_ text: String) throws {
        try Data(text.utf8).write(to: AgentSettings.fileURL(besides: file))
    }
}

private func initializeInstructions(_ environment: MCPEnvironment, clientInfo: JSONValue?) async throws -> JSONValue? {
    let client = Client(tools: MCPTool.all, environment: environment)
    var params: [String: JSONValue] = ["protocolVersion": "2025-11-25", "capabilities": [:]]
    params["clientInfo"] = clientInfo
    await client.request(1, "initialize", .object(params))
    return try await client.end().map(parse).first?.result?["instructions"]
}

private func initialized(_ environment: MCPEnvironment, clientInfo: JSONValue) async throws -> (instructions: JSONValue?, tools: [String]?) {
    let client = Client(tools: MCPTool.all, environment: environment)
    await client.request(1, "initialize", ["protocolVersion": "2025-11-25", "capabilities": [:], "clientInfo": clientInfo])
    let instructions = try await client.next()?.result?["instructions"]
    await client.request(2, "tools/list")
    return (instructions, toolNames(try await client.end().map(parse).first?.result?["tools"]))
}

private func withPushRepo(_ body: (URL, StateFolder) async throws -> Void) async throws {
    let builder = try RepoBuilder()
    defer { try? builder.remove() }
    try builder.write("a.txt", "one\n")
    _ = try builder.commit("Initial commit")
    try await withStateFolder { state in
        try state.write([])
        try await body(builder.root, state)
    }
}

private func pushEnvironment(_ folder: URL, _ state: StateFolder) -> MCPEnvironment {
    MCPEnvironment(
        defaultFolder: folder, stateFile: state.file, isAppRunning: { true }, openInApp: { _, _ in }, progressInterval: .milliseconds(50), version: "1.2.3")
}

private func pushWindow(_ root: URL) -> WindowSelection {
    WindowSelection(repo: root.path, report: .empty, sent: SentSelection(id: UUID(), at: Date().addingTimeInterval(60), report: .empty))
}

private let stubTools = [
    stub("now", "Answers at once.") { _ in .result(text: "done", isError: false) },
    stub("failing", "Fails at once.") { _ in .result(text: "broken", isError: true) },
    stub("waiting", "Waits until cancelled.") { _ in
        do {
            try await Task.sleep(for: .seconds(3600))
            return .result(text: "late", isError: false)
        } catch {
            return .cancelled
        }
    },
    stub("stopping", "Answers when cancelled.") { _ in
        try? await Task.sleep(for: .seconds(3600))
        return .result(text: "stopped", isError: false)
    },
    stub("echo", "Answers with its arguments.") { arguments in .result(text: encode(.object(arguments)), isError: false) },
]

private func stub(_ name: String, _ description: String, call: @escaping @Sendable ([String: JSONValue]) async -> MCPCallOutcome) -> MCPTool {
    MCPTool(
        name: name, title: name.prefix(1).uppercased() + name.dropFirst(), group: .places, description: description,
        inputSchema: .object(["type": "object", "additionalProperties": false]), annotations: ["readOnlyHint": true],
        call: { arguments, _ in await call(arguments) })
}

private let stubEnvironment = MCPEnvironment(
    defaultFolder: URL(fileURLWithPath: "/nonexistent", isDirectory: true), stateFile: URL(fileURLWithPath: "/nonexistent/selection.json"),
    isAppRunning: { false }, openInApp: { _, _ in }, progressInterval: .milliseconds(50), version: "1.2.3")

private func stateEnvironment(_ state: StateFolder) -> MCPEnvironment {
    MCPEnvironment(
        defaultFolder: state.folder, stateFile: state.file, isAppRunning: { true }, openInApp: { _, _ in }, progressInterval: .milliseconds(50),
        version: "1.2.3")
}

private let sentSelection = SentSelection(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_802), report: .empty)

private final class Client: Sendable {
    let server: MCPServer
    private let output = Output()

    init(tools: [MCPTool] = stubTools, resources: [MCPResource] = [], environment: MCPEnvironment = stubEnvironment) {
        let output = output
        server = MCPServer(tools: tools, resources: resources, environment: environment) { await output.append($0) }
    }

    static func initialized(tools: [MCPTool] = stubTools, resources: [MCPResource] = [], environment: MCPEnvironment = stubEnvironment) async throws -> Client {
        let client = Client(tools: tools, resources: resources, environment: environment)
        await client.request(1, "initialize", ["protocolVersion": "2025-11-25"])
        _ = try await client.next()
        return client
    }

    func send(_ line: String) async {
        await server.receive(.message(Data(line.utf8)))
    }

    func request(_ id: JSONValue, _ method: String, _ params: JSONValue? = nil) async {
        var message: [String: JSONValue] = ["jsonrpc": "2.0", "id": id, "method": .string(method)]
        message["params"] = params
        await send(encode(.object(message)))
    }

    func next() async throws -> JSONValue? {
        try await output.next().map(parse)
    }

    func end() async throws -> [String] {
        await server.finish()
        await output.finish()
        var rest: [String] = []
        while let line = await output.next() { rest.append(String(decoding: line, as: UTF8.self)) }
        return rest
    }

    func answers() async throws -> [JSONValue] {
        try await end().map { try withoutErrorMessage(parse($0)) }
    }
}

private actor Output {
    private var lines: [Data] = [], waiting: CheckedContinuation<Data?, Never>?, isFinished = false

    func append(_ line: Data) {
        guard let waiting else { return lines.append(line) }
        self.waiting = nil
        waiting.resume(returning: line)
    }

    func finish() {
        isFinished = true
        waiting?.resume(returning: nil)
        waiting = nil
    }

    func next() async -> Data? {
        if !lines.isEmpty { return lines.removeFirst() }
        if isFinished { return nil }
        return await withCheckedContinuation { waiting = $0 }
    }
}

private func parse(_ line: String) throws -> JSONValue {
    try parse(Data(line.utf8))
}

private func parse(_ data: Data) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: data)
}

private func encode(_ value: JSONValue) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return String(decoding: try! encoder.encode(value), as: UTF8.self)
}

private func result(_ id: JSONValue, _ result: [String: JSONValue]) -> JSONValue {
    .object(["jsonrpc": "2.0", "id": id, "result": .object(result)])
}

private func withoutErrorMessage(_ answer: JSONValue) -> JSONValue {
    guard case .object(var object) = answer, case .object(var error) = object["error"] else { return answer }
    error["message"] = nil
    object["error"] = .object(error)
    return .object(object)
}

private func error(_ id: JSONValue, _ code: Int) -> JSONValue {
    .object(["jsonrpc": "2.0", "id": id, "error": .object(["code": .number(Double(code))])])
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(uniqueKeysWithValues: elements)) }
}

extension JSONValue {
    subscript(key: String) -> JSONValue? {
        guard case .object(let object) = self else { return nil }
        return object[key]
    }

    var result: JSONValue? { self["result"] }
    var error: JSONValue? { self["error"] }
}

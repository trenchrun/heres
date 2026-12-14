import Foundation
import GitCore
import Testing
@testable import heres_cli

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let plugin = root.appendingPathComponent("plugin", isDirectory: true)
private let commands = ["review", "this", "walkthrough", "worktrees"]
private let argumentHints = ["review": "[focus]", "walkthrough": "[what]", "this": "<request>"]
/// The events the plugin and the hand-added setup register: every one `heres hook` takes but `PermissionRequest`.
private let registeredEvents = Set(CLI.hookEvents).subtracting(["PermissionRequest"])

private func json(_ url: URL) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "\(url.path) isn't a JSON object")
}

private func pluginFile(_ path: String) -> URL {
    plugin.appendingPathComponent(path, isDirectory: false)
}

private func claudeCodeDoc() throws -> String {
    try String(contentsOf: root.appendingPathComponent("docs/claude-code.md"), encoding: .utf8)
}

private func claudeCodeDocJSONBlocks() throws -> [[String: Any]] {
    try claudeCodeDoc().matches(of: /```json\n(?<body>[\s\S]*?)```/).map { match in
        try #require(JSONSerialization.jsonObject(with: Data(match.output.body.utf8)) as? [String: Any], "a docs/claude-code.md json block isn't an object")
    }
}

private func hookGroups() throws -> [String: [[String: Any]]] {
    try #require(json(pluginFile("hooks/hooks.json"))["hooks"] as? [String: [[String: Any]]])
}

private func command(_ name: String) -> URL {
    pluginFile("skills/\(name)/SKILL.md")
}

private func commandText(_ name: String) throws -> String {
    try String(contentsOf: command(name), encoding: .utf8)
}

private func frontmatter(_ name: String) throws -> [(key: String, value: String)] {
    let lines = try commandText(name).components(separatedBy: "\n")
    try #require(lines.first == "---")
    let end = try #require(lines.dropFirst().firstIndex(of: "---"))
    return try lines[1..<end].map { line in
        let parts = line.split(separator: ":", maxSplits: 1)
        try #require(parts.count == 2, "\(line) isn't a key and a value on one line")
        return (String(parts[0]), parts[1].trimmingCharacters(in: .whitespaces))
    }
}

private func body(_ name: String) throws -> String {
    let text = try commandText(name)
    let end = try #require(text.dropFirst(4).range(of: "\n---\n"))
    return String(text[end.upperBound...])
}

private let scripts = ["heres.sh", "hook.sh", "mcp.sh"]
private let subcommands = [("hook.sh", "hook"), ("mcp.sh", "mcp")]
private let marketplaceCommand = #"PATH="$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers" heres plugin path"#

private struct ScriptRun {
    let status: Int32
    let stdout: String
    let stderr: String
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-scripts-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return URL(fileURLWithPath: try #require(realpath(folder.path, nil).map { path in defer { free(path) }; return String(cString: path) }))
}

private func copyScripts(to folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for script in scripts {
        try FileManager.default.copyItem(at: pluginFile("scripts/\(script)"), to: folder.appendingPathComponent(script))
    }
}

private func writeStub(at url: URL, prefix: String = "") throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\necho \(prefix)\"$@\"\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

private func linkedScripts(in folder: URL, to target: URL) throws -> URL {
    let link = folder.appendingPathComponent("cache/scripts", isDirectory: true)
    try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    return link
}

private func runScript(_ script: URL, path: String) throws -> ScriptRun {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path]
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    process.environment = ["PATH": path]
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = stdout
    process.standardError = stderr
    try process.run()
    let out = stdout.fileHandleForReading.readDataToEndOfFile()
    let err = stderr.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return ScriptRun(status: process.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
}

private func temporaryApp() throws -> URL {
    let app = FileManager.default.temporaryDirectory.appendingPathComponent("heres-plugin-\(UUID().uuidString)/Heres.app", isDirectory: true)
    try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/Resources/plugin"), withIntermediateDirectories: true)
    return app
}

@Suite struct PluginTests {
    @Test func theManifestNamesThePluginHeres() throws {
        #expect(try json(pluginFile(".claude-plugin/plugin.json"))["name"] as? String == "heres")
    }

    @Test func theManifestsVersionIsTheApps() throws {
        let info = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: root.appendingPathComponent("resources/Info.plist")), format: nil)
                as? [String: Any])
        let version = try #require(info["CFBundleShortVersionString"] as? String)

        #expect(try json(pluginFile(".claude-plugin/plugin.json"))["version"] as? String == version)
    }

    @Test func theManifestHasALicenseHomepageAndAuthor() throws {
        let manifest = try json(pluginFile(".claude-plugin/plugin.json"))

        #expect(manifest["license"] as? String == "MIT")
        #expect(manifest["homepage"] as? String == "https://github.com/trenchrun/heres")
        let author = (manifest["author"] as? [String: Any])?["name"] as? String
        #expect(author != nil && author != "")
    }

    @Test func theIconIsASquarePNGWithinTheDirectorysLimits() throws {
        let data = try Data(contentsOf: pluginFile(".claude-plugin/icon.png"))
        let bigEndian = { (offset: Int) in data[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) } }

        #expect(data.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        #expect(data.count < 2 * 1024 * 1024)
        let (width, height) = (bigEndian(16), bigEndian(20))
        #expect(width == height)
        #expect((512...2048).contains(width))
    }

    @Test func theHooksFileHoldsOnlyHooks() throws {
        #expect(try json(pluginFile("hooks/hooks.json")).keys.sorted() == ["hooks"])
    }

    @Test func eachRegisteredEventRunsTheHookScriptOnceWithoutAShell() throws {
        let groups = try hookGroups()

        #expect(Set(groups.keys) == registeredEvents)
        for (event, entries) in groups {
            #expect(entries.count == 1, "\(event)")
            let hooks = try #require(entries.first?["hooks"] as? [[String: Any]], "\(event)")
            #expect(hooks.count == 1, "\(event)")
            #expect(hooks.first?.keys.sorted() == ["args", "command", "type"], "\(event)")
            #expect(hooks.first?["type"] as? String == "command", "\(event)")
            #expect(hooks.first?["command"] as? String == "bash", "\(event)")
            #expect(hooks.first?["args"] as? [String] == ["${CLAUDE_PLUGIN_ROOT}/scripts/hook.sh"], "\(event)")
        }
    }

    @Test func onlyAskUserQuestionAndTheIdleAndPermissionPromptsAreMatched() throws {
        let matchers = try hookGroups().compactMapValues { $0.first?["matcher"] as? String }

        #expect(matchers == ["PreToolUse": "AskUserQuestion", "Notification": "idle_prompt|permission_prompt"])
    }

    @Test func theClaudeCodeDocsHooksBlockRegistersThePluginsEventsAndMatchersWithHeresHook() throws {
        let block = try #require(try claudeCodeDocJSONBlocks().first { $0.keys.sorted() == ["hooks"] })
        let documented = try #require(block["hooks"] as? [String: [[String: Any]]])
        let plugin = try hookGroups()

        #expect(Set(documented.keys) == Set(plugin.keys))
        for (event, entries) in documented {
            #expect(entries.count == 1, "\(event)")
            #expect(entries.first?["matcher"] as? String == plugin[event]?.first?["matcher"] as? String, "\(event)")
            #expect(entries.first?["hooks"] as? [[String: String]] == [["type": "command", "command": "heres hook"]], "\(event)")
        }
    }

    @Test func theServerRunsTheServerScriptWithoutAShell() throws {
        let servers = try #require(json(pluginFile(".mcp.json"))["mcpServers"] as? [String: [String: Any]])

        #expect(servers.keys.sorted() == ["heres"])
        #expect(servers["heres"]?.keys.sorted() == ["args", "command"])
        #expect(servers["heres"]?["command"] as? String == "bash")
        #expect(servers["heres"]?["args"] as? [String] == ["${CLAUDE_PLUGIN_ROOT}/scripts/mcp.sh"])
        #expect(try claudeCodeDoc().contains("claude mcp add --scope user heres -- heres mcp"))
    }

    @Test(arguments: subcommands) func insideAnAppAScriptRunsTheAppsHeresThroughALinkWithoutPATH(_ script: String, _ subcommand: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pluginScripts = folder.appendingPathComponent("Fake.app/Contents/Resources/plugin/scripts", isDirectory: true)
        try copyScripts(to: pluginScripts)
        try writeStub(at: folder.appendingPathComponent("Fake.app/Contents/Helpers/heres"))
        let link = try linkedScripts(in: folder, to: pluginScripts)

        let run = try runScript(link.appendingPathComponent(script), path: "/usr/bin:/bin")

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout == "\(subcommand)\n")
    }

    @Test(arguments: subcommands) func insideAnAppAScriptPrefersTheAppsHeresToPATHs(_ script: String, _ subcommand: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pluginScripts = folder.appendingPathComponent("Fake.app/Contents/Resources/plugin/scripts", isDirectory: true)
        try copyScripts(to: pluginScripts)
        try writeStub(at: folder.appendingPathComponent("Fake.app/Contents/Helpers/heres"))
        try writeStub(at: folder.appendingPathComponent("bin/heres"), prefix: "path ")

        let run = try runScript(pluginScripts.appendingPathComponent(script), path: "\(folder.path)/bin:/usr/bin:/bin")

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout == "\(subcommand)\n")
    }

    @Test(arguments: subcommands) func outsideAnAppAScriptRunsPATHsHeres(_ script: String, _ subcommand: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pluginScripts = folder.appendingPathComponent("plugin/scripts", isDirectory: true)
        try copyScripts(to: pluginScripts)
        try writeStub(at: folder.appendingPathComponent("bin/heres"), prefix: "path ")

        let run = try runScript(pluginScripts.appendingPathComponent(script), path: "\(folder.path)/bin:/usr/bin:/bin")

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout == "path \(subcommand)\n")
    }

    @Test(arguments: subcommands) func withoutAnAppOrPATHsHeresAScriptFailsNamingItsResolvedFolder(_ script: String, _ subcommand: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pluginScripts = folder.appendingPathComponent("plugin/scripts", isDirectory: true)
        try copyScripts(to: pluginScripts)
        let link = try linkedScripts(in: folder, to: pluginScripts)

        let run = try runScript(link.appendingPathComponent(script), path: "/usr/bin:/bin")

        #expect(run.status == 1)
        #expect(run.stdout == "")
        #expect(run.stderr == """
            Heres isn't in the app this plugin was installed from (\(pluginScripts.path)), and heres isn't on PATH. \
            Open Heres and choose Connect to Claude, or reinstall the plugin.

            """)
    }

    @Test func theMarketplaceIsNamedHeresWithAnOwner() throws {
        let marketplace = try json(root.appendingPathComponent(".claude-plugin/marketplace.json"))

        #expect(marketplace["name"] as? String == "heres")
        let owner = (marketplace["owner"] as? [String: Any])?["name"] as? String
        #expect(owner != nil && owner != "")
    }

    @Test func theMarketplacesOnePluginIsLinkedFromHeresPluginPathWithTheApplicationsFoldersOnPATH() throws {
        let marketplace = try json(root.appendingPathComponent(".claude-plugin/marketplace.json"))
        let plugins = try #require(marketplace["plugins"] as? [[String: Any]])

        #expect(plugins.count == 1)
        #expect(try plugins.first?["name"] as? String == json(pluginFile(".claude-plugin/plugin.json"))["name"] as? String)
        #expect(plugins.first?["source"] as? [String: String] == ["source": "command", "command": marketplaceCommand, "mode": "link"])
    }

    @Test func outsideAnAppTheFolderIsntFound() {
        #expect(throws: CLIError("heres plugin path works only for the heres command inside Heres.app, not one built with swift run.")) {
            try CLI.pluginFolder(app: nil)
        }
    }

    @Test func anAppWithoutTheManifestNamesItsPath() throws {
        let app = try temporaryApp()
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }

        #expect(throws: CLIError("Heres.app has no Claude Code plugin: \(app.path)/Contents/Resources/plugin/.claude-plugin/plugin.json is missing.")) {
            try CLI.pluginFolder(app: app)
        }
    }

    @Test func anAppWithTheManifestReturnsThePluginFolder() throws {
        let app = try temporaryApp()
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        let folder = app.appendingPathComponent("Contents/Resources/plugin", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".claude-plugin"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: folder.appendingPathComponent(".claude-plugin/plugin.json"))

        #expect(try CLI.pluginFolder(app: app).path == folder.path)
    }

    @Test func theSkillsFolderHoldsTheFourCommandsAndHeres() throws {
        let folders = try FileManager.default.contentsOfDirectory(atPath: pluginFile("skills").path).filter { !$0.hasPrefix(".") }

        #expect(folders.sorted() == (commands + ["heres"]).sorted())
    }

    @Test(arguments: commands) func aCommandsFrontmatterNamesItsFolderAndOnlyTheUserInvokesIt(_ name: String) throws {
        let fields = try frontmatter(name)
        let keys = ["name", "description", "disable-model-invocation"] + (argumentHints[name] == nil ? [] : ["argument-hint"])

        #expect(fields.map(\.key).sorted() == keys.sorted())
        #expect(fields.first { $0.key == "name" }?.value == name)
        #expect(fields.first { $0.key == "disable-model-invocation" }?.value == "true")
    }

    @Test(arguments: commands) func aCommandsArgumentHintIsThePlans(_ name: String) throws {
        let hint = try frontmatter(name).first { $0.key == "argument-hint" }?.value

        #expect(hint == argumentHints[name])
    }

    @Test(arguments: commands) func aCommandsDescriptionIsAPlainYAMLValue(_ name: String) throws {
        let value = try #require(try frontmatter(name).first { $0.key == "description" }?.value)

        #expect(!value.isEmpty)
        #expect(!value.contains(": ") && !value.contains(" #"))
        #expect(!"\"'[]{}>|*&!%@`#".contains(value.first ?? " "))
    }

    @Test(arguments: commands) func aCommandIsWithinItsCap(_ name: String) throws {
        #expect(try Data(contentsOf: command(name)).count <= AgentCosts.pluginCommand)
    }

    @Test(arguments: commands) func aCommandsBodyUsesItsArguments(_ name: String) throws {
        #expect(try body(name).contains("$ARGUMENTS"))
    }

    @Test(arguments: commands) func everySkillFileACommandPointsToExists(_ name: String) throws {
        let files = try body(name).matches(of: /\$\{CLAUDE_PLUGIN_ROOT\}\/skills\/heres\/(?<file>[A-Za-z0-9_.-]+)/).map { String($0.output.file) }

        #expect(!files.isEmpty)
        for file in files {
            #expect(FileManager.default.fileExists(atPath: pluginFile("skills/heres/\(file)").path), "\(file)")
        }
    }
}

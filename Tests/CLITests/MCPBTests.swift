import Foundation
import Testing

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let bundle = root.appendingPathComponent("mcpb", isDirectory: true)
private let script = bundle.appendingPathComponent("server/heres-mcp")
private let missingAppMessage = "Heres isn't in ~/Applications or /Applications. Move Heres.app to your Applications folder, then restart Claude."

private func json(_ url: URL) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "\(url.path) isn't a JSON object")
}

private func manifest() throws -> [String: Any] {
    try json(bundle.appendingPathComponent("manifest.json"))
}

private struct ScriptRun {
    let status: Int32
    let stdout: String
    let stderr: String
}

private func temporaryHome() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-mcpb-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func runScript(home: URL, input: String) throws -> ScriptRun {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path]
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    process.environment = ["PATH": "/usr/bin:/bin", "HOME": home.path]
    let stdin = Pipe()
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardInput = stdin
    process.standardOutput = stdout
    process.standardError = stderr
    try process.run()
    stdin.fileHandleForWriting.write(Data(input.utf8))
    try stdin.fileHandleForWriting.close()
    let out = stdout.fileHandleForReading.readDataToEndOfFile()
    let err = stderr.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return ScriptRun(status: process.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
}

@Suite struct MCPBTests {
    @Test func theManifestNamesTheBundleAndItsAuthor() throws {
        let manifest = try manifest()

        #expect(manifest["manifest_version"] as? String == "0.3")
        #expect(manifest["name"] as? String == "heres")
        #expect(manifest["display_name"] as? String == "Heres")
        #expect(manifest["description"] as? String
            == "Lets Claude read the comments you write in Heres, the Mac app that shows what your AI agent changed, and reply to them.")
        #expect((manifest["author"] as? [String: Any])?["name"] as? String == "Max Toskhoparan")
        #expect(manifest["homepage"] as? String == "https://github.com/trenchrun/heres")
        #expect(manifest["license"] as? String == "MIT")
        #expect((manifest["compatibility"] as? [String: Any])?["platforms"] as? [String] == ["darwin"])
    }

    @Test func theManifestsVersionIsTheAppsAndThePlugins() throws {
        let info = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: root.appendingPathComponent("resources/Info.plist")), format: nil)
                as? [String: Any])
        let plugin = try json(root.appendingPathComponent("plugin/.claude-plugin/plugin.json"))
        let version = try #require(info["CFBundleShortVersionString"] as? String)

        #expect(try manifest()["version"] as? String == version)
        #expect(plugin["version"] as? String == version)
    }

    @Test func theServerRunsTheEntryPointWithBashAndPassesHome() throws {
        let server = try #require(try manifest()["server"] as? [String: Any])
        let config = try #require(server["mcp_config"] as? [String: Any])

        #expect(server["type"] as? String == "binary")
        #expect(server["entry_point"] as? String == "server/heres-mcp")
        #expect(config["command"] as? String == "/bin/bash")
        #expect(config["args"] as? [String] == ["${__dirname}/server/heres-mcp"])
        #expect(config["env"] as? [String: String] == ["HOME": "${HOME}"])
    }

    @Test func theEntryPointIsAnExecutableFileInTheFolder() throws {
        let entryPoint = try #require((try manifest()["server"] as? [String: Any])?["entry_point"] as? String)
        let path = bundle.appendingPathComponent(entryPoint).path

        #expect(FileManager.default.isExecutableFile(atPath: path))
    }

    @Test func theIconIsThePluginsCopiedInAtBuild() throws {
        let icon = root.appendingPathComponent("plugin/.claude-plugin/icon.png")
        let png = try Data(contentsOf: icon)

        #expect(try manifest()["icon"] as? String == "icon.png")
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func theScriptRunsMCPFromTheAppInTheHomeApplicationsFolderWithItsInput() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let helper = home.appendingPathComponent("Applications/Heres.app/Contents/Helpers/heres")
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho \"$@\"\ncat\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)

        let result = try runScript(home: home, input: "{\"jsonrpc\":\"2.0\"}\n")

        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "mcp\n{\"jsonrpc\":\"2.0\"}\n")
    }

    @Test(.disabled(if: FileManager.default.fileExists(atPath: "/Applications/Heres.app"), "/Applications holds Heres"))
    func theScriptWithoutAnAppNamesBothFolders() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let result = try runScript(home: home, input: "")

        #expect(result.status == 1)
        #expect(result.stdout == "")
        #expect(result.stderr == missingAppMessage + "\n")
    }
}

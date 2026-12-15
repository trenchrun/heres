import Foundation
import Testing

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let current = "1.10.2"

private func infoPlistText(version: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent("resources/Info.plist"), encoding: .utf8)
        .replacing(#/(?<head><key>(?:CFBundleShortVersionString|CFBundleVersion)</key>\s*<string>)[^<]*/#) { "\($0.head)\(version)" }
}

private let pluginManifest = "plugin/.claude-plugin/plugin.json"
private let bundleManifest = "mcpb/manifest.json"
private let manifests = [pluginManifest, bundleManifest]

private func manifestText(_ path: String, version: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        .replacing(#/(?<head>\n  "version": ")[^"]*/#) { "\($0.head)\(version)" }
}

private func manifestTexts(version: String) throws -> [String: String] {
    try Dictionary(uniqueKeysWithValues: manifests.map { ($0, try manifestText($0, version: version)) })
}

private struct Bump {
    let status: Int32
    let stdout: String
    let stderr: String
}

private struct Copy {
    let folder: URL

    var infoPlist: URL { folder.appendingPathComponent("resources/Info.plist") }

    func manifest(_ path: String) -> URL {
        folder.appendingPathComponent(path)
    }

    func bump(_ arguments: [String]) throws -> Bump {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [folder.appendingPathComponent("scripts/bump-version.sh").path] + arguments
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.environment = ["PATH": "/usr/bin:/bin"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let out = stdout.fileHandleForReading.readDataToEndOfFile()
        let err = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Bump(status: process.terminationStatus, stdout: String(decoding: out, as: UTF8.self), stderr: String(decoding: err, as: UTF8.self))
    }

    func versions() throws -> [String?] {
        let info = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: infoPlist), format: nil) as? [String: Any])
        let manifestVersions = try manifests.map { path in
            try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifest(path))) as? [String: Any])["version"] as? String
        }
        return [info["CFBundleShortVersionString"] as? String, info["CFBundleVersion"] as? String] + manifestVersions
    }

    func holds(infoPlist infoText: String, manifests jsonTexts: [String: String]) throws -> Bool {
        try Data(contentsOf: infoPlist) == Data(infoText.utf8)
            && jsonTexts.allSatisfy { path, text in try Data(contentsOf: manifest(path)) == Data(text.utf8) }
    }

    func isUnchanged() throws -> Bool {
        try holds(infoPlist: infoPlistText(version: current), manifests: manifestTexts(version: current))
    }
}

private func withCopy(manifest replaced: (path: String, text: String)? = nil, _ body: (Copy) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-bump-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = Copy(folder: folder)
    for path in ["scripts", "resources", "plugin/.claude-plugin", "mcpb"] {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    try FileManager.default.copyItem(at: root.appendingPathComponent("scripts/bump-version.sh"), to: folder.appendingPathComponent("scripts/bump-version.sh"))
    try Data(infoPlistText(version: current).utf8).write(to: copy.infoPlist)
    for path in manifests {
        let text = try replaced.flatMap { $0.path == path ? $0.text : nil } ?? manifestText(path, version: current)
        try Data(text.utf8).write(to: copy.manifest(path))
    }
    if replaced == nil {
        try #require(try copy.versions() == [current, current, current, current])
    }
    try body(copy)
}

@Suite struct BumpVersionTests {
    @Test(arguments: ["1.10.3", "1.10.10", "1.11.0", "2.0.0"])
    func aHigherVersionReplacesOnlyTheFourValues(version: String) throws {
        try withCopy { copy in
            let result = try copy.bump([version])

            #expect(result.status == 0, "\(result.stderr)")
            #expect(try copy.versions() == [version, version, version, version])
            #expect(try copy.holds(infoPlist: infoPlistText(version: version), manifests: manifestTexts(version: version)))
        }
    }

    @Test func aBumpPrintsTheCurrentAndTheNewVersion() throws {
        try withCopy { copy in
            let result = try copy.bump(["1.11.0"])

            #expect(result.stdout.contains(current) && result.stdout.contains("1.11.0"), "\(result.stdout)")
        }
    }

    @Test(arguments: [[], ["1.11.0", "1.12.0"]])
    func aMissingOrExtraArgumentPrintsTheUsageWithoutWriting(arguments: [String]) throws {
        try withCopy { copy in
            let result = try copy.bump(arguments)

            #expect(result.status != 0)
            #expect(result.stderr.contains("Usage: scripts/bump-version.sh <major>.<minor>.<patch>"), "\(result.stderr)")
            #expect(try copy.isUnchanged())
        }
    }

    @Test(arguments: ["", "1.11", "1.11.0.1", "v1.11.0", "1.11.0-beta.1", "1.11.0+1", "01.11.0", "1.011.0", "a.b.c", " 1.11.0"])
    func aMalformedVersionNamesTheExpectedFormWithoutWriting(version: String) throws {
        try withCopy { copy in
            let result = try copy.bump([version])

            #expect(result.status != 0)
            #expect(result.stderr.contains("<major>.<minor>.<patch>"), "\(result.stderr)")
            #expect(try copy.isUnchanged())
        }
    }

    @Test(arguments: ["1.10.2", "1.10.1", "1.9.99", "0.99.99"])
    func aVersionNotHigherThanTheCurrentNamesItWithoutWriting(version: String) throws {
        try withCopy { copy in
            let result = try copy.bump([version])

            #expect(result.status != 0)
            #expect(result.stderr.contains(current), "\(result.stderr)")
            #expect(try copy.isUnchanged())
        }
    }

    @Test(arguments: manifests)
    func aManifestWithoutAVersionLineIsNamedBeforeInfoPlistChanges(path: String) throws {
        let jsonText = try manifestText(path, version: current).replacing(#/\n  "version": "[^"]*",/#, with: "")
        try #require(!jsonText.contains("\"version\""))
        try withCopy(manifest: (path, jsonText)) { copy in
            let result = try copy.bump(["1.11.0"])

            #expect(result.status != 0)
            #expect(result.stderr.contains(path), "\(result.stderr)")
            #expect(try Data(contentsOf: copy.infoPlist) == Data(infoPlistText(version: current).utf8))
        }
    }
}

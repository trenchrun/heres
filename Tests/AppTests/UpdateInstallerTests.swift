import CryptoKit
import Foundation
import Testing
@testable import Heres

private let identifier = "io.github.trenchrun.heres"

private struct StubVerifier: BundleVerifier {
    var refusal: String?

    func verify(_ app: URL, identifier: String, teamID: String) throws(UpdateError) {
        if let refusal { throw UpdateError(message: refusal) }
    }
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-installer-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

private func writeApp(at app: URL, version: String, identifier: String = identifier) throws {
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS", isDirectory: true), withIntermediateDirectories: true)
    let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleExecutable": "Heres"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
    let executable = contents.appendingPathComponent("MacOS/Heres")
    try Data("#!/bin/sh\n".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
}

private func version(of app: URL) throws -> String? {
    let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    return (try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["CFBundleShortVersionString"] as? String
}

private enum Layout {
    case correct, appElsewhere
}

private func makeRelease(
    in folder: URL, version: String = "0.6.0", appVersion: String? = nil, appIdentifier: String = identifier, layout: Layout = .correct,
    checksum: ((String) -> String)? = nil
) throws -> Release {
    let source = folder.appendingPathComponent("source", isDirectory: true)
    let top = layout == .correct ? "heres-\(version)" : "other"
    try writeApp(at: source.appendingPathComponent("\(top)/Heres.app", isDirectory: true), version: appVersion ?? version, identifier: appIdentifier)
    let archive = folder.appendingPathComponent("heres-\(version)-arm64.tar.gz")
    let tar = Process()
    tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    tar.arguments = ["--no-mac-metadata", "--no-xattrs", "-czf", archive.path, "-C", source.path, top]
    try tar.run()
    tar.waitUntilExit()
    #expect(tar.terminationStatus == 0)
    let digest = SHA256.hash(data: try Data(contentsOf: archive)).map { String(format: "%02x", $0) }.joined()
    let line = checksum?(digest) ?? "\(digest)  \(archive.lastPathComponent)\n"
    let checksumFile = folder.appendingPathComponent("\(archive.lastPathComponent).sha256")
    try Data(line.utf8).write(to: checksumFile)
    return Release(
        version: AppVersion(version)!, page: URL(string: "https://github.com/trenchrun/heres/releases/tag/v\(version)")!, archive: archive,
        checksum: checksumFile, diskImage: folder.appendingPathComponent("heres-\(version)-arm64.dmg")
    )
}

@MainActor private func runningBundle(in folder: URL, version: String = "0.5.0") throws -> URL {
    let bundle = folder.appendingPathComponent("Apps/Heres.app", isDirectory: true)
    try writeApp(at: bundle, version: version)
    return bundle
}

@MainActor private func installer(_ bundle: URL, current: String = "0.5.0", verifier: StubVerifier = StubVerifier(), staging: URL? = nil) -> UpdateInstaller {
    UpdateInstaller(
        bundleURL: bundle, current: AppVersion(current)!, teamID: "ABCDE12345", session: .shared, verifier: verifier, stagingParent: staging
    )
}

@MainActor private func refusal(_ installer: UpdateInstaller, _ release: Release) async -> String? {
    do throws(UpdateError) {
        _ = try await installer.prepare(release) { _ in }
        return nil
    } catch {
        return error.message
    }
}

@Suite struct UpdateInstallerTests {
    @MainActor @Test func aCorrectArchivePreparesAndSwapsIntoTheRunningBundle() async throws {
        let folder = try temporaryFolder()
        let release = try makeRelease(in: folder)
        let bundle = try runningBundle(in: folder)
        var fractions: [Double] = []

        let prepared = try await installer(bundle).prepare(release) { fractions.append($0) }
        #expect(prepared.version == AppVersion("0.6.0"))
        #expect(prepared.app.lastPathComponent == "Heres.app")
        #expect(fractions.last == 1)
        #expect(fractions == fractions.sorted())
        try installer(bundle).install(prepared)

        #expect(try version(of: bundle) == "0.6.0")
        #expect(!FileManager.default.fileExists(atPath: prepared.staging.path))
    }

    @MainActor @Test func theStagingFolderIsOnTheAppsVolume() async throws {
        let folder = try temporaryFolder()
        let release = try makeRelease(in: folder)
        let bundle = try runningBundle(in: folder)
        let installer = installer(bundle)

        let prepared = try await installer.prepare(release) { _ in }
        defer { installer.discard(prepared) }
        let volume = { (url: URL) in try url.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject }
        #expect(try volume(prepared.staging) == volume(bundle))
    }

    @MainActor @Test(arguments: [
        ("checksum mismatch", "The download's checksum doesn't match the release's."),
        ("malformed checksum", "The release's checksum file doesn't start with a SHA-256."),
        ("wrong layout", "The update's archive doesn't hold heres-0.6.0/Heres.app."),
        ("other version", "The update's version, 0.7.0, isn't the release's, 0.6.0."),
        ("not newer", "The update's version, 0.6.0, isn't newer than this copy's, 0.6.0."),
        ("other identifier", "The update's bundle identifier, com.example.other, isn't Heres'."),
        ("verifier refuses", "The update isn't signed by Heres' developer."),
    ])
    func aRefusedReleaseNamesWhyAndLeavesTheAppAsItWas(refused: String, reason: String) async throws {
        let folder = try temporaryFolder()
        let staging = folder.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let current = refused == "not newer" ? "0.6.0" : "0.5.0"
        let bundle = try runningBundle(in: folder, version: current)
        let release: Release = switch refused {
        case "checksum mismatch": try makeRelease(in: folder) { _ in String(repeating: "0", count: 64) + "  heres-0.6.0-arm64.tar.gz\n" }
        case "malformed checksum": try makeRelease(in: folder) { String($0.dropLast()) + "  heres-0.6.0-arm64.tar.gz\n" }
        case "wrong layout": try makeRelease(in: folder, layout: .appElsewhere)
        case "other version": try makeRelease(in: folder, appVersion: "0.7.0")
        case "other identifier": try makeRelease(in: folder, appIdentifier: "com.example.other")
        default: try makeRelease(in: folder)
        }
        let verifier = StubVerifier(refusal: refused == "verifier refuses" ? "The update isn't signed by Heres' developer." : nil)

        #expect(await refusal(installer(bundle, current: current, verifier: verifier, staging: staging), release) == reason)
        #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
        #expect(try version(of: bundle) == current)
    }

    @MainActor @Test func aDownloadThatFailsNamesItsAddress() async throws {
        let folder = try temporaryFolder()
        let staging = folder.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let bundle = try runningBundle(in: folder)
        let release = try makeRelease(in: folder)
        try FileManager.default.removeItem(at: release.archive)

        let message = await refusal(installer(bundle, staging: staging), release)
        #expect(message?.hasPrefix("Heres couldn't download \(release.archive.lastPathComponent):") == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
    }

    @MainActor @Test func aChecksumFileOver1KiBIsRefused() async throws {
        let folder = try temporaryFolder()
        let staging = folder.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let bundle = try runningBundle(in: folder)
        let release = try makeRelease(in: folder) { $0 + String(repeating: " ", count: 1024) }

        let message = await refusal(installer(bundle, staging: staging), release)
        #expect(message == "The download of \(release.checksum.lastPathComponent) is larger than Heres expects.")
        #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
    }

    @MainActor @Test func discardRemovesTheStagingFolder() async throws {
        let folder = try temporaryFolder()
        let release = try makeRelease(in: folder)
        let bundle = try runningBundle(in: folder)
        let installer = installer(bundle)

        let prepared = try await installer.prepare(release) { _ in }
        installer.discard(prepared)

        #expect(!FileManager.default.fileExists(atPath: prepared.staging.path))
        #expect(try version(of: bundle) == "0.5.0")
    }

    @Test func theSignatureVerifierRefusesAnUnsignedBundle() throws {
        let app = try temporaryFolder().appendingPathComponent("Heres.app", isDirectory: true)
        try writeApp(at: app, version: "0.6.0")

        #expect(throws: UpdateError(message: "The update isn't signed by Heres' developer: code object is not signed at all")) {
            try SignatureVerifier().verify(app, identifier: identifier, teamID: "ABCDE12345")
        }
    }

    @Test func theSignatureVerifierRefusesAnAdHocSignature() throws {
        let app = try temporaryFolder().appendingPathComponent("Heres.app", isDirectory: true)
        try writeApp(at: app, version: "0.6.0")
        let executable = app.appendingPathComponent("Contents/MacOS/Heres")
        try FileManager.default.removeItem(at: executable)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--force", "--sign", "-", "--identifier", identifier, app.path]
        codesign.standardError = FileHandle.nullDevice
        try codesign.run()
        codesign.waitUntilExit()
        try #require(codesign.terminationStatus == 0)

        #expect(throws: UpdateError(message: "The update isn't signed by Heres' developer: code failed to satisfy specified code requirement(s)")) {
            try SignatureVerifier().verify(app, identifier: identifier, teamID: "ABCDE12345")
        }
    }
}

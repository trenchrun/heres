import CryptoKit
import Foundation
import Security

/// A release downloaded, checked and extracted into a staging folder, ready to swap in.
struct PreparedUpdate: Sendable, Equatable {
    let staging: URL
    let app: URL
    let version: AppVersion
}

/// Checks that an app bundle is signed by Heres' developer.
protocol BundleVerifier: Sendable {
    func verify(_ app: URL, identifier: String, teamID: String) throws(UpdateError)
}

/// Checks a bundle's signature with Security's static code checks against the Developer ID team's requirement.
struct SignatureVerifier: BundleVerifier {
    func verify(_ app: URL, identifier: String, teamID: String) throws(UpdateError) {
        // both go into the requirement's text, so neither may hold a quote
        let allowed = { (text: String) in !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") } }
        guard allowed(identifier), allowed(teamID) else { throw Self.refusal("the identifier or team isn't valid") }
        var code: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard status == errSecSuccess, let code else { throw Self.refusal(status) }
        var requirement: SecRequirement?
        let text = #"anchor apple generic and identifier "\#(identifier)" and certificate leaf[subject.OU] = "\#(teamID)""#
        status = SecRequirementCreateWithString(text as CFString, [], &requirement)
        guard status == errSecSuccess, let requirement else { throw Self.refusal(status) }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        // the status's message, such as "code object is not signed at all", says more than the error's description
        status = SecStaticCodeCheckValidityWithErrors(code, flags, requirement, nil)
        guard status == errSecSuccess else { throw Self.refusal(status) }
    }

    private static func refusal(_ status: OSStatus) -> UpdateError {
        refusal(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
    }

    private static func refusal(_ reason: String) -> UpdateError {
        UpdateError(message: "The update isn't signed by Heres' developer: \(reason)")
    }
}

/// Downloads a release beside the app, verifies it, and swaps it into the app's place.
@MainActor final class UpdateInstaller {
    /// Heres' bundle identifier, which the new app must have.
    static let identifier = "io.github.trenchrun.heres"

    private static let checksumLimit = 1024
    private static let archiveLimit = 200 * 1024 * 1024

    private let bundleURL: URL
    private let current: AppVersion
    private let teamID: String
    private let session: URLSession
    private let verifier: any BundleVerifier
    private let stagingParent: URL?

    /// `stagingParent` holds the staging folder; nil puts it in the item replacement folder of the app's volume.
    init(bundleURL: URL, current: AppVersion, teamID: String, session: URLSession, verifier: any BundleVerifier, stagingParent: URL? = nil) {
        self.bundleURL = bundleURL
        self.current = current
        self.teamID = teamID
        self.session = session
        self.verifier = verifier
        self.stagingParent = stagingParent
    }

    /// Downloads, checks, extracts and verifies the release in a staging folder on the app's volume; reports progress from 0 to 1.
    func prepare(_ release: Release, progress: @escaping @MainActor (Double) -> Void) async throws(UpdateError) -> PreparedUpdate {
        let staging = try makeStaging()
        do throws(UpdateError) {
            let checksumFile = staging.appendingPathComponent(release.checksum.lastPathComponent)
            try await Self.download(release.checksum, to: checksumFile, limit: Self.checksumLimit, session: session) { _ in }
            let expected = try Self.checksum(in: checksumFile)
            let archive = staging.appendingPathComponent(release.archive.lastPathComponent)
            try await Self.download(release.archive, to: archive, limit: Self.archiveLimit, session: session) { await progress($0) }
            progress(1)
            guard try await Self.sha256(of: archive) == expected else { throw UpdateError(message: "The download's checksum doesn't match the release's.") }
            let app = try await Self.extract(archive, version: release.version, into: staging)
            try verifier.verify(app, identifier: Self.identifier, teamID: teamID)
            try check(app, release: release)
            return PreparedUpdate(staging: staging, app: app, version: release.version)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    /// Replaces the app at `bundleURL` with the staged one and removes the staging folder.
    func install(_ prepared: PreparedUpdate) throws(UpdateError) {
        defer { discard(prepared) }
        do {
            _ = try FileManager.default.replaceItemAt(bundleURL, withItemAt: prepared.app)
        } catch {
            throw UpdateError(message: "Heres couldn't replace itself: \(error.localizedDescription)")
        }
    }

    func discard(_ prepared: PreparedUpdate) {
        do {
            try FileManager.default.removeItem(at: prepared.staging)
        } catch {
            NSLog("Heres couldn't remove the update's staging folder: %@", error.localizedDescription)
        }
    }

    private func makeStaging() throws(UpdateError) -> URL {
        do {
            if let stagingParent {
                let staging = stagingParent.appendingPathComponent("heres-update-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
                return staging
            }
            return try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundleURL, create: true)
        } catch {
            throw UpdateError(message: "Heres couldn't make a folder for the update: \(error.localizedDescription)")
        }
    }

    private func check(_ app: URL, release: Release) throws(UpdateError) {
        let info = (try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        let identifier = info["CFBundleIdentifier"] as? String ?? "none"
        guard identifier == Self.identifier else { throw UpdateError(message: "The update's bundle identifier, \(identifier), isn't Heres'.") }
        let text = info["CFBundleShortVersionString"] as? String ?? "none"
        guard let version = AppVersion(text), version == release.version else {
            throw UpdateError(message: "The update's version, \(text), isn't the release's, \(release.version).")
        }
        guard version > current else { throw UpdateError(message: "The update's version, \(version), isn't newer than this copy's, \(current).") }
    }

    // streams the download into `file`, refusing more than `limit` bytes, and reports the fraction received when its length is known
    private nonisolated static func download(
        _ url: URL, to file: URL, limit: Int, session: URLSession, progress: @escaping @Sendable (Double) async -> Void
    ) async throws(UpdateError) {
        let name = url.lastPathComponent
        do {
            let (bytes, response) = try await session.bytes(from: url)
            if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
                throw UpdateError(message: "GitHub answered the download of \(name) with status \(status).")
            }
            let expected = response.expectedContentLength
            guard expected <= limit else { throw UpdateError(message: "The download of \(name) is larger than Heres expects.") }
            guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
                throw UpdateError(message: "Heres couldn't write \(name) to \(file.deletingLastPathComponent().path).")
            }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            var buffer = Data(capacity: 1 << 16), received = 0
            func flush() async throws {
                received += buffer.count
                guard received <= limit else { throw UpdateError(message: "The download of \(name) is larger than Heres expects.") }
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if expected > 0 { await progress(min(Double(received) / Double(expected), 1)) }
            }
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count == 1 << 16 { try await flush() }
            }
            try await flush()
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError(message: "Heres couldn't download \(name): \(error.localizedDescription)")
        }
    }

    private static func checksum(in file: URL) throws(UpdateError) -> String {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let field = text.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        guard field.count == 64, field.allSatisfy(\.isHexDigit) else {
            throw UpdateError(message: "The release's checksum file doesn't start with a SHA-256.")
        }
        return field.lowercased()
    }

    private nonisolated static func sha256(of file: URL) async throws(UpdateError) -> String {
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var hash = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        } catch {
            throw UpdateError(message: "Heres couldn't read the download: \(error.localizedDescription)")
        }
    }

    // bsdtar refuses absolute paths and `..` unless asked, and the app must still resolve inside staging, as a link could lead out
    private static func extract(_ archive: URL, version: AppVersion, into staging: URL) async throws(UpdateError) -> URL {
        let tar = URL(fileURLWithPath: "/usr/bin/tar")
        let run: ClaudeRun
        do throws(ProgramError) {
            run = try await Program.run(tar, ["-xzf", archive.path, "-C", staging.path], in: nil, environment: nil, timeout: .seconds(120))
        } catch {
            switch error {
            case .launch(let reason): throw UpdateError(message: "Heres couldn't run \(tar.path): \(reason)")
            case .timeout: throw UpdateError(message: "Extracting the update took too long and was stopped.")
            }
        }
        guard run.exitCode == 0 else {
            throw UpdateError(message: "Heres couldn't extract the update: \(run.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        let folder = "heres-\(version)"
        let app = staging.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("Heres.app", isDirectory: true)
        let root = staging.resolvingSymlinksInPath().path + "/"
        var isDirectory: ObjCBool = false
        let isLink = (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? true
        guard FileManager.default.fileExists(atPath: app.path, isDirectory: &isDirectory), isDirectory.boolValue, !isLink,
              app.resolvingSymlinksInPath().path.hasPrefix(root)
        else { throw UpdateError(message: "The update's archive doesn't hold \(folder)/Heres.app.") }
        return app
    }
}

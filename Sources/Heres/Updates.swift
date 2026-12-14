import Foundation
import GitCore
import Security

/// A version `major.minor.patch`, ordered by its numbers.
struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    let major: Int, minor: Int, patch: Int

    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
        guard parts.count == 3, numbers.count == 3 else { return nil }
        (major, minor, patch) = (numbers[0], numbers[1], numbers[2])
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct UpdateError: Error, Sendable, Equatable {
    let message: String
}

/// The latest release in the feed and the assets Heres needs.
struct Release: Sendable, Equatable {
    let version: AppVersion
    let page: URL, archive: URL, checksum: URL, diskImage: URL

    /// Parses the feed's reply; its URLs must be https, or files when `feedIsFile`; throws naming what isn't as expected.
    static func parse(_ data: Data, feedIsFile: Bool) throws(UpdateError) -> Release {
        guard case .object(let fields)? = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw UpdateError(message: "The release feed wasn't the JSON object Heres expected.")
        }
        guard case .string(let tag) = fields["tag_name"] else { throw UpdateError(message: "The release feed has no tag_name.") }
        guard tag.hasPrefix("v"), let version = AppVersion(String(tag.dropFirst())) else {
            throw UpdateError(message: "The release's tag \(tag) isn't v<major>.<minor>.<patch>.")
        }
        guard case .string(let page) = fields["html_url"] else { throw UpdateError(message: "The release feed has no html_url.") }
        guard case .array(let assets) = fields["assets"] else { throw UpdateError(message: "The release feed has no assets.") }
        func address(_ text: String, of name: String) throws(UpdateError) -> URL {
            guard let url = URL(string: text), url.scheme == "https" || (feedIsFile && url.isFileURL) else {
                throw UpdateError(message: "The release's \(name) isn't at an https address: \(text)")
            }
            return url
        }
        func asset(_ suffix: String) throws(UpdateError) -> URL {
            let name = "heres-\(version)-\(suffix)"
            for case .object(let asset) in assets where asset["name"] == .string(name) {
                guard case .string(let url) = asset["browser_download_url"] else {
                    throw UpdateError(message: "The release's asset \(name) has no browser_download_url.")
                }
                return try address(url, of: name)
            }
            throw UpdateError(message: "The release has no asset named \(name).")
        }
        return Release(
            version: version, page: try address(page, of: "page"), archive: try asset("arm64.tar.gz"), checksum: try asset("arm64.tar.gz.sha256"),
            diskImage: try asset("arm64.dmg")
        )
    }
}

/// Whether this copy of Heres can replace itself.
enum Eligibility: Sendable, Equatable {
    case canInstall, homebrew, unsigned, location(AppLocation), notWritable

    /// The folders Homebrew keeps its casks in: `/opt/homebrew/Caskroom` and `/usr/local/Caskroom`.
    static let caskrooms = [URL(fileURLWithPath: "/opt/homebrew/Caskroom", isDirectory: true), URL(fileURLWithPath: "/usr/local/Caskroom", isDirectory: true)]

    /// Homebrew first, then a missing Developer ID team, a place that won't stay, and a bundle or folder the user can't write.
    static func check(bundleURL: URL, teamID: String?, caskrooms: [URL], fileManager: FileManager) -> Eligibility {
        if isHomebrew(bundleURL, caskrooms: caskrooms, fileManager: fileManager) { return .homebrew }
        if teamID == nil { return .unsigned }
        let location = AppLocation.check(bundleURL: bundleURL)
        if location != .stable { return .location(location) }
        guard fileManager.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path), fileManager.isWritableFile(atPath: bundleURL.path) else {
            return .notWritable
        }
        return .canInstall
    }

    /// Why Heres can't update itself, or nil when it can.
    var reason: String? {
        switch self {
        case .canInstall: nil
        case .homebrew: "Homebrew installed Heres: update it with brew upgrade heres."
        case .unsigned: "This copy of Heres can't update itself here: it isn't signed with a Developer ID."
        case .location: "Heres can't update itself here: it's running from a place that won't stay. Quit Heres, drag it to Applications and open it from there."
        case .notWritable: "Heres can't update itself here: you can't change the folder it's in."
        }
    }

    // a cask's app is moved out of the Caskroom, which keeps a link to it in the version's folder
    private static func isHomebrew(_ bundleURL: URL, caskrooms: [URL], fileManager: FileManager) -> Bool {
        let running = bundleURL.resolvingSymlinksInPath().path
        for caskroom in caskrooms {
            let cask = caskroom.appendingPathComponent("heres", isDirectory: true)
            for version in (try? fileManager.contentsOfDirectory(atPath: cask.path)) ?? [] {
                let app = cask.appendingPathComponent(version, isDirectory: true).appendingPathComponent("Heres.app")
                guard (try? fileManager.destinationOfSymbolicLink(atPath: app.path)) != nil else { continue }
                if app.resolvingSymlinksInPath().path == running { return true }
            }
        }
        return false
    }
}

/// Checks the feed when due or asked, and remembers the last check and the skipped version.
@MainActor final class UpdateChecker {
    /// GitHub's latest release of Heres.
    static let defaultFeed = URL(string: "https://api.github.com/repos/trenchrun/heres/releases/latest")!

    private static let checksKey = "checksForUpdates"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let skippedKey = "skippedUpdateVersion"
    private static let interval: TimeInterval = 24 * 3600

    let current: AppVersion
    let eligibility: Eligibility
    private let feed: URL
    private let defaults: UserDefaults
    private let session: URLSession
    private let now: () -> Date

    init(feed: URL, current: AppVersion, eligibility: Eligibility, defaults: UserDefaults, session: URLSession, now: @escaping () -> Date) {
        self.feed = feed
        self.current = current
        self.eligibility = eligibility
        self.defaults = defaults
        self.session = session
        self.now = now
    }

    /// The stored switch for automatic checks, on while unset.
    var checksAutomatically: Bool {
        get { defaults.object(forKey: Self.checksKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.checksKey) }
    }

    /// The feed from `HERES_UPDATE_FEED` in the environment, else `defaultFeed`.
    static func feed(environment: [String: String]) -> URL {
        environment["HERES_UPDATE_FEED"].flatMap { URL(string: $0) } ?? defaultFeed
    }

    /// The newer release to show, when automatic checks are on, Heres can install, a day has passed, and it isn't skipped.
    func checkIfDue() async -> Release? {
        guard checksAutomatically, eligibility == .canInstall else { return nil }
        if let last = defaults.object(forKey: Self.lastCheckKey) as? Date, now().timeIntervalSince(last) < Self.interval { return nil }
        do throws(UpdateError) {
            guard let release = try await check(), release.version.description != defaults.string(forKey: Self.skippedKey) else { return nil }
            return release
        } catch {
            NSLog("Heres couldn't check for updates: %@", error.message)
            return nil
        }
    }

    /// The newer release, or nil when Heres is up to date.
    func check() async throws(UpdateError) -> Release? {
        var request = URLRequest(url: feed, timeoutInterval: 30)
        request.setValue("Heres/\(current)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw UpdateError(message: error.localizedDescription)
        }
        if let status = (response as? HTTPURLResponse)?.statusCode {
            switch status {
            case 200: break
            // GitHub answers 404 while the repository has no release
            case 404:
                defaults.set(now(), forKey: Self.lastCheckKey)
                return nil
            case 403, 429: throw UpdateError(message: "GitHub's limit for update checks was reached. Try again in an hour.")
            default: throw UpdateError(message: "GitHub answered the update check with status \(status).")
            }
        }
        let release = try Release.parse(data, feedIsFile: feed.isFileURL)
        defaults.set(now(), forKey: Self.lastCheckKey)
        return release.version > current ? release : nil
    }

    func skip(_ version: AppVersion) {
        defaults.set(version.description, forKey: Self.skippedKey)
    }

    /// The running app's Developer ID team, from its own signature, or nil when it's signed ad hoc.
    nonisolated static func runningTeamID() -> String? {
        var code: SecCode?, staticCode: SecStaticCode?, information: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess
        else { return nil }
        return (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

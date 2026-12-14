# Step 7: Update check

## Goal

Heres learns of new versions from GitHub Releases: automatically at launch and once a day where it can update itself, and from Heres ▸ Check for Updates… at any time. A newer version shows the update window, with Download… for now. Step 9 adds Install and Relaunch.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/Updates.swift` | new: the feed, versions, eligibility, the schedule and the stored keys |
| `Sources/Heres/UpdateWindowController.swift` | new: the update window |
| `Sources/Heres/MainMenu.swift` | Heres ▸ Check for Updates…, after About Heres |
| `Sources/Heres/AppDelegate.swift` | starts the checker; the menu action |
| `Tests/AppTests/UpdatesTests.swift` | new |
| `README.md` | Privacy names the update check |
| `docs/install.md` | Updating: Heres checks for new versions |
| `docs/development.md` | `HERES_UPDATE_FEED` and a feed file for tests |
| `CLAUDE.md` | the Heres line, and the rules on network besides git |

## Change surface

### Types

```swift
/// A version `major.minor.patch`, ordered by its numbers.
struct AppVersion: Comparable, Sendable, CustomStringConvertible { init?(_ text: String) }

/// The latest release in the feed and the assets Heres needs.
struct Release: Sendable, Equatable {
    let version: AppVersion
    let page: URL, archive: URL, checksum: URL, diskImage: URL
    /// Parses the feed's reply; asset URLs must be https, or files when `feedIsFile`; throws naming what isn't as expected.
    static func parse(_ data: Data, feedIsFile: Bool) throws(UpdateError) -> Release
}

/// Whether this copy of Heres can replace itself.
enum Eligibility: Sendable, Equatable {
    case canInstall, homebrew, unsigned, location(AppLocation), notWritable
    static func check(bundleURL: URL, teamID: String?, caskrooms: [URL], fileManager: FileManager) -> Eligibility
}

struct UpdateError: Error, Sendable, Equatable { let message: String }

/// Checks the feed when due or asked, and remembers the last check and the skipped version.
@MainActor final class UpdateChecker {
    init(feed: URL, current: AppVersion, eligibility: Eligibility, defaults: UserDefaults, session: URLSession, now: @escaping () -> Date)
    /// The newer release to show, when automatic checks are on, Heres can install, a day has passed, and it isn't skipped.
    func checkIfDue() async -> Release?
    /// The newer release, or nil when Heres is up to date.
    func check() async throws(UpdateError) -> Release?
    func skip(_ version: AppVersion)
    /// The running app's Developer ID team, from its own signature, or nil when it's signed ad hoc.
    nonisolated static func runningTeamID() -> String?
}
```

Example call site, in `AppDelegate`:

```swift
let release = await updates.checkIfDue()
```

### The feed

- **Request.** `GET` `HERES_UPDATE_FEED` from Heres' environment, else `https://api.github.com/repos/trenchrun/heres/releases/latest`. It sends `User-Agent: Heres/<version>`, `Accept: application/vnd.github+json` and `X-GitHub-Api-Version: 2022-11-28`, with a 30-second timeout.
- **Fields relied on:**
  - `tag_name`: `v<major>.<minor>.<patch>`;
  - `html_url`;
  - `assets[]`, each with `name` and `browser_download_url`, named `heres-<version>-arm64.tar.gz`, `heres-<version>-arm64.tar.gz.sha256` and `heres-<version>-arm64.dmg`.

  A missing field or asset is an error naming it.
- **Statuses:**
  - 404 means no release yet: up to date.
  - 403 and 429: "GitHub's limit for update checks was reached. Try again in an hour."
  - Any other status names itself.

### Eligibility

Checked in this order:

1. `homebrew`: a `Caskroom/heres/<version>/Heres.app`, under `/opt/homebrew` or `/usr/local`, is a symlink resolving to the running bundle.
2. `unsigned`: `teamID` is nil.
3. `location`: `AppLocation.check` isn't `stable`.
4. `notWritable`: the user can't write the bundle's parent folder or the bundle.
5. Otherwise `canInstall`.

### Stored data (`UserDefaults`, the app's domain)

| Key | Value | Absent |
|---|---|---|
| `checksForUpdates` | Bool | on |
| `lastUpdateCheck` | Date of the last successful check | due now |
| `skippedUpdateVersion` | String `major.minor.patch` | none skipped |

These keys are new, so there are no older values to handle.

### The schedule

- **`checkIfDue`** checks when `checksForUpdates` is on, the eligibility is `canInstall`, and 24 hours have passed since `lastUpdateCheck`. A failure is logged and retried at the next due time, without a window.
- **The app** calls it once at launch, then hourly while Heres runs. It shows a release at most once per launch, unless asked.
- **`check`,** from the menu, ignores the switch, the time and the skipped version. It records `lastUpdateCheck` on success.

### The update window (view)

`UpdateWindowController.show(_ state: UpdateState, automatic: Bool)`: one window, brought forward when it shows already.

| State | Shows | Buttons |
|---|---|---|
| `checking` | "Checking for updates…" with a spinner | Cancel |
| `upToDate` | "Heres <current> is the latest version." | OK |
| `available` + `canInstall` | "Heres <new> is available. You have <current>." and Release Notes | Download…, Later, Skip This Version |
| `available` + `homebrew` | the versions, and "Homebrew installed Heres: update it with brew upgrade heres." | Copy Command, OK |
| `available` + `unsigned`, `location` or `notWritable` | the versions, and why Heres can't update itself here | Download…, OK |
| `failed` | "Heres couldn't check for updates." and the message | OK |

- An automatic check shows only `available`.
- Download… opens the release's disk image address in the default browser.
- Release Notes opens the release page.
- Skip This Version calls `skip`.

### `CLAUDE.md` (approved with the plan)

- **The Heres line** gains the update checker and window, and Check for Updates….
- **The rules** gain a sub-item: "Besides git, Heres contacts only GitHub, for the update check: automatically while its switch is on and Heres can update itself, and from Check for Updates…."

## Verification

- **`swift test --filter UpdatesTests`:**
  - **Feed:** a full reply parses. A tag without `v` or with four numbers, a missing asset, and an http asset are refused, with names. File assets are accepted only for a file feed.
  - **Versions:** `1.10.0 > 1.9.9`, equality, and text that isn't three numbers.
  - **Eligibility,** on temporary folders: a Caskroom link to the bundle; no team; a translocated path; a folder without write permission; then `canInstall`.
  - **Schedule:** `checkIfDue` with an injected clock and a `UserDefaults` suite. Not due within 24 hours, off with the switch, off unless `canInstall`, the skipped version not shown, and `lastUpdateCheck` written on success only.
  - **Statuses:** 404, 403, 429 and a 500, served by a stub `URLProtocol` in the session's configuration.
- **`scripts/build.sh debug`.**
- **Asked first, one launch** with `open --env HERES_UPDATE_FEED=file:///<scratch>/latest.json build/Heres.app`, where the file feed names version 99.0.0 with file assets:
  - No window opens at launch: a debug build is `unsigned`.
  - Check for Updates… shows the version with "can't update itself here" and Download…. Release Notes opens the page.
  - The same feed at version 0.0.1 shows up to date.
  - A malformed feed shows the failure with its message.

## Left to later steps

The switch and Check Now in Settings and the assistant come in step 8. Install and Relaunch comes in step 9.

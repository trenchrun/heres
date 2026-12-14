# Step 3: Setup in the app

## Goal

The app gains the setup's backend: it finds Claude Code, reads whether Heres' plugin is connected, and connects it after a sheet. It also starts Apple's Command Line Tools installer and checks where Heres runs from. The Settings bridge answers the setup's requests, which steps 4 and 5 show. Opening a folder without git offers the installer instead of a bare error.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/ClaudeCode.swift` | new: finding `claude`, the status, the connect plan and run, the message to paste |
| `Sources/Heres/SetupChecks.swift` | new: `AppLocation` and `GitToolsInstaller` |
| `Sources/GitCore/SettingsRequest.swift` | the new kinds |
| `Sources/Heres/SettingsBridge.swift` | answers them, asynchronously, with injected services; the sheet |
| `Sources/Heres/ModeStore.swift` | `defaultTools`, for the sheet's and alert's vocabulary |
| `Sources/Heres/AppWords.swift` | the sheet's and the git alert's texts in both vocabularies |
| `Sources/Heres/AppDelegate.swift` | builds the services; the git alert's Install button; the Open panel for `openFolder` |
| `Tests/AppTests/ClaudeCodeTests.swift` | new |
| `Tests/AppTests/SetupChecksTests.swift` | new |
| `Tests/AppTests/SettingsBridgeTests.swift` | the new kinds |
| `Tests/GitCoreTests/SettingsRequestTests.swift` | decoding the new kinds |
| `CLAUDE.md` | Architecture's Heres line, and the rules (below) |

## Change surface

### `ClaudeCode`

```swift
/// Finds the user's Claude Code and connects Heres' plugin through its `claude plugin` commands.
struct ClaudeCode: Sendable {
    /// The marketplace entry's command, which Connect accepts and no other.
    static let marketplaceCommand: String
    static let marketplaceSource = "trenchrun/heres"
    static let pluginID = "heres@heres"
    /// `~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude`, `~/.claude/local/claude`, under `home`.
    static func candidates(home: URL) -> [URL]
    static func find(candidates: [URL], fileManager: FileManager) -> URL?
    /// The message for a Claude Code session to install the plugin itself, with `helpers` first on PATH.
    static func pasteMessage(helpers: URL) -> String

    init(runner: any ClaudeRunner)
    func status() async throws(SetupError) -> ClaudeStatus
    func plan() async throws(SetupError) -> ConnectPlan
    func connect(_ plan: ConnectPlan) async throws(SetupError) -> ClaudeStatus
}

enum ClaudeStatus: Sendable, Equatable { case notConnected, disabled(version: String), connected(version: String) }
/// What Connect will change: shown in its sheet, then run.
struct ConnectPlan: Sendable, Equatable { var addsMarketplace: Bool; var installed: Bool; var enables: Bool }
struct SetupError: Error, Sendable, Equatable { let message: String }

protocol ClaudeRunner: Sendable {
    func run(_ arguments: [String], timeout: Duration) async throws(SetupError) -> ClaudeRun
}
struct ClaudeRun: Sendable, Equatable { let exitCode: Int32; let stdout: String; let stderr: String }
/// Runs `claude` with `Process`, no shell, from `home`, with `helpers` first on the environment's PATH.
struct ProcessClaudeRunner: ClaudeRunner { init(executable: URL, helpers: URL, home: URL, environment: [String: String]) }
```

Example call site, in `SettingsBridge`:

```swift
let status = try await ClaudeCode(runner: services.claudeRunner(executable)).connect(plan)
```

### The commands `ClaudeCode` runs

Every run passes `--json`. Heres reads only the last non-empty stdout line as a JSON object. Without one, the failure is the run's stderr.

| Purpose | Arguments | Relies on |
|---|---|---|
| Status | `plugin list --json` | an array; the entry with `"id": "heres@heres"` and `"scope": "user"`: `enabled`, `version` |
| Plan | `plugin marketplace list --json` | an array; an entry with `"name": "heres"` |
| Install, marketplace added | `plugin install heres@heres --scope user --json` | the result line |
| Install, no marketplace | `plugin install heres --marketplace trenchrun/heres --scope user --json` | the result line |
| Reconnect | `plugin update heres@heres --scope user --json` | the result line |
| Enable | `plugin enable heres@heres --scope user --json` | the result line |
| Accept | the install or update arguments plus `--accept-command <sha256>` | the result line |

**The result line:** `{"command", "outcome": "ok"|"failed", "message", "failureCode"?, "shownCommand"?: {"command", "mode", "sha256", …}}`.

**Timeouts:** 30 s for the lists, 180 s for install and update, which may clone the marketplace.

### Connect's algorithm

1. `plan()` reads the status and the marketplaces.
   - `installed` is true for a user-scope entry.
   - `enables` is true for a disabled entry.
   - `addsMarketplace` is true while no `heres` marketplace is listed.
2. `connect(plan)` installs, or updates when `installed`. When a marketplace is already listed, it installs `heres@heres` from it. Otherwise it passes `--marketplace`.
3. The result decides what follows:
   - `"outcome": "ok"`: go on to step 4.
   - `"failureCode": "command_source_refused"` with `shownCommand.command == marketplaceCommand` and `shownCommand.mode == "link"`: repeat the run with `--accept-command <shownCommand.sha256>`, which must answer `ok`.
   - A refused command that differs: fail with "The marketplace asks Claude Code to run a command Heres didn't show you: <command>. Heres didn't accept it." No acceptance runs.
   - Any other failure: fail with the result's `message`.
4. When `enables`, run Enable, which must answer `ok`.
5. Return `status()`.

### `SetupChecks`

```swift
/// Whether Heres runs from a place that stays: not translocated, and not on a read-only volume such as its disk image.
enum AppLocation: String, Sendable { case stable, translocated, readOnly
    static func check(bundleURL: URL) -> AppLocation }

/// Starts Apple's Command Line Tools installer, and remembers for this launch that it was asked for.
@MainActor final class GitToolsInstaller {
    private(set) var requested: Bool
    func request() async throws(SetupError)
    /// The outcome of `xcode-select --install`'s exit status and output: requested, or the failure to show.
    nonisolated static func outcome(exitCode: Int32, output: String) -> Result<Void, SetupError>
}
```

- `translocated`: the bundle path contains `/AppTranslocation/`. `readOnly`: the bundle's volume reports `volumeIsReadOnly`.
- `request()` runs `/usr/bin/xcode-select --install` with `Process` and waits for it to exit. It returns once Apple's dialog is requested.
- `outcome`: output containing "no install could be requested" fails with that output. Any other run counts as requested, including "already installed", after which the git check decides.

### The Settings request kinds (interface)

| Kind | Params | Reply data |
|---|---|---|
| `setup` | none | `{ git: { state: 'found'\|'missing'\|'installing', path: string\|null }, location: 'stable'\|'translocated'\|'readOnly', helpers: string }` |
| `claudeStatus` | none | `{ state: 'notFound'\|'notConnected'\|'disabled'\|'connected'\|'failed', version: string\|null, message: string\|null, terminal: string, pasteMessage: string }` |
| `connectClaude` | none | `{ cancelled: boolean, status: <claudeStatus data> }` |
| `installGitTools` | none | `{}` |
| `copyText` | `{ text }`, a string of at most 10,000 characters | `{}` |
| `openFolder` | none | `{}`, after showing the Open panel |
| `closeSetup` | none | `{}`, after closing the window the page is in |

- **`setup`:**
  - `git.state` is `found` when `GitLocator.find` succeeds, with its path. Otherwise it is `installing` while `GitToolsInstaller.requested`, else `missing`.
  - `helpers` is the running app's `Contents/Helpers` path.
- **`claudeStatus`:**
  - `failed` carries the `SetupError`'s message.
  - `terminal` is `claude plugin install heres --marketplace trenchrun/heres`.
  - `version` is set for `disabled` and `connected`.
- **`connectClaude` failures,** each refused before anything runs except `claudeFailed`:
  - `cantConnectHere`, while the location isn't `stable`, with the message "Heres is running from a place that won't stay. Quit Heres, drag it to Applications and open it from there.";
  - `claudeNotFound`, without a `claude` executable;
  - `claudeFailed`, with the `SetupError`'s message.
- **`installGitTools`** fails as `gitToolsFailed` with the outcome's message.

### `SettingsBridge`

- New kinds are answered by `func reply(to request: SettingsRequest, window: NSWindow?) async -> BridgeReply`. The handler takes the window from `message.webView?.window`. Existing kinds answer as today.
- Its services are injected:
  - git's candidates and `DeveloperTools`;
  - the bundle URL and the home folder;
  - Claude Code's candidates and a runner factory;
  - the `GitToolsInstaller`;
  - the Open panel action;
  - the confirmation, which shows the sheet in the app and is a stub in tests.

### Texts (`AppText`, both vocabularies)

| Case | Holds |
|---|---|
| `connectClaude`, `connectClaudeDetail` | the sheet's title, and its lines: the marketplace from GitHub when `addsMarketplace`; installing for all projects, or updating; enabling when `enables`; `{command}` shown in full as what links the plugin to this copy of Heres; what new sessions get; "Heres changes nothing else" |
| `connectButton`, `reconnectButton` | the default button |
| `gitMissing`, `gitMissingDetail`, `installGitTools` | the alert's title, detail and button |

- **Git terms** name the marketplace, `heres@heres`, git and the Command Line Tools, and mention Homebrew's git.
- **Plain words** say "a free download from Apple to read your folder's history" and what Apple's dialog asks: Install, the license, and the wait. They say Xcode isn't needed.

`ModeStore.defaultTools` is the default mode's resolved tools, or Engineering's while none is chosen.

### The git alert

When opening a folder fails with `developerToolsMissing`, the alert gains two buttons, `installGitTools` and Cancel. Install runs `GitToolsInstaller.request()`, then shows Settings. A failed request shows its message in a second alert.

### `CLAUDE.md` (approved with the plan)

- **The Heres line** gains: finding Claude Code and connecting its plugin through `claude plugin`, after a sheet; starting Apple's Command Line Tools installer; the location check.
- **The rules** gain a sub-item under "Never changes your work unasked": "Besides git, the app runs only `/usr/bin/xcode-select --install` from Install Command Line Tools… and the user's `claude` (`plugin list` and `marketplace list` to read, and install, update and enable only from Connect after its sheet), each with `Process`, never through a shell."

## Verification

- **`swift test --filter ClaudeCodeTests`,** on a scripted runner that records arguments and returns result lines like the scratch runs' (`command_source_refused` with `shownCommand`, `ok`, `declared`):
  - Status: no entry; enabled; disabled; a project-scope entry ignored; malformed JSON names what was expected; a failed run without JSON gives its stderr.
  - Plan: each combination of marketplace and entry.
  - Connect:
    - from GitHub, and from a listed marketplace;
    - refused, then accepted with the reported sha256;
    - a different command, or mode `copy`, refused with no acceptance run;
    - another failure's message;
    - update when installed;
    - enable when disabled.

    The recorded arguments match the table exactly.
  - `marketplaceCommand` equals the command in `.claude-plugin/marketplace.json`, read from the checkout.
  - `pasteMessage` holds the quoted helpers path, the `--marketplace` install and `--yes`.
  - `find` returns the first executable candidate.
- **`swift test --filter ClaudeCodeTests`** also runs `ProcessClaudeRunner` once against a stub `claude` in a temporary folder. The stub prints its working directory, PATH and arguments. The test checks that the directory is the given home, PATH starts with the helpers, and an argument with spaces arrives whole.
- **`swift test --filter SetupChecksTests`:** a translocated path; a temporary folder is `stable`; each `outcome` case.
- **`swift test --filter SettingsBridgeTests`:**
  - `setup` for found, missing and installing git;
  - `claudeStatus` without `claude`, with its paste message;
  - `connectClaude` cancelled by the stub confirmation, with no install run, and refused while `translocated`;
  - `copyText`.
- **`swift test --filter SettingsRequestTests`:** each new kind decodes. Unknown params are refused. `copyText` needs a string within the limit.
- **`swift test --filter AppWordsTests`:** both vocabularies hold the new cases.
- `swift test` and `scripts/build.sh debug` pass.

## Left to later steps

The pages that show these replies: Settings in step 4, the assistant in step 5.

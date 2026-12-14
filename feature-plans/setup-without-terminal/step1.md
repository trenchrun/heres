# Step 1: Git check

## Goal

GitCore tells a real git from Apple's stub by checking files, without running it. When only the stub is left without developer tools behind it, finding git fails with a new error that says what to install. The app, the CLI and the hook then never open Apple's installer dialog by accident.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitLocator.swift` | `DeveloperTools`, and `find` counts `/usr/bin/git` only when the tools hold git |
| `Sources/GitCore/GitError.swift` | the `developerToolsMissing` case |
| `Sources/GitCore/BridgeReply.swift` | its code and message |
| `Sources/heres-cli/CLI.swift` | `CLIError` adds the install command to that error's message |
| `Tests/GitCoreTests/GitLocatorTests.swift` | the folder rule and the stub's cases |
| `Tests/GitCoreTests/BridgeReplyTests.swift` | the new code |
| `Tests/CLITests/CLITests.swift` | the CLI's message |
| `CLAUDE.md` | Architecture's GitCore line: "finds git, telling Apple's stub without developer tools from a real git" |

## Change surface

### Types

```swift
/// Where Apple's `/usr/bin/git` stub looks for a real git: `DEVELOPER_DIR`, the `xcode-select` link, then the default folders.
public struct DeveloperTools: Sendable, Equatable {
    public var environment: [String: String]
    public var selectLink: URL
    public var defaultFolders: [URL]
    /// The process environment, `/var/db/xcode_select_link`, then Xcode's and the Command Line Tools' developer folders.
    public static var system: DeveloperTools { get }
    /// Whether the folder the stub uses holds an executable `usr/bin/git`.
    public func holdGit(fileManager: FileManager) -> Bool
}

public enum GitLocator {
    /// Apple's stub, which opens the Command Line Tools installer when no developer folder holds git.
    public static let appleStub: URL
    public static func find(
        candidates: [URL] = defaultCandidates, developerTools: DeveloperTools = .system, fileManager: FileManager = .default
    ) throws(GitError) -> URL
}

/// Only Apple's git stub was found, and no developer folder behind it holds git.
case developerToolsMissing
```

`Xcode's developer folder` is `/Applications/Xcode.app/Contents/Developer`. The Command Line Tools' folder is `/Library/Developer/CommandLineTools`.

### The folder rule

`holdGit` checks only the first of these that applies:

1. `DEVELOPER_DIR` is set and not empty: that folder, or its `Contents/Developer` when it names an `.app`.
2. `selectLink` exists: the folder it resolves to.
3. Otherwise each default folder, in order.

The folder must hold an executable regular file at `usr/bin/git`, following symlinks. A link to a missing folder fails the check.

### `find`

1. Candidates are tried in order, as today: Homebrew's two, then `appleStub`.
2. `appleStub` counts only when `developerTools.holdGit` is true. A candidate list without `appleStub` is unaffected, as in the existing tests.
3. If `appleStub` is an executable file but was refused by step 2, and nothing else matched: throw `developerToolsMissing`.
4. Otherwise, with nothing found: `gitNotFound(searched:)` as today.

### Reply and messages

- **`BridgeReply`:** code `developerToolsMissing`, message "Git isn't installed. Heres needs Apple's Command Line Developer Tools, which include git."
- **`CLIError(GitError)`:** for this case, the message, a newline, then "Install them with: xcode-select --install".

## Verification

- **`swift test --filter GitLocatorTests`:**
  - `DEVELOPER_DIR` naming a folder with git, and an `.app` whose `Contents/Developer` holds git.
  - A `DEVELOPER_DIR` without git refuses, even when the default folders hold it.
  - The select link to a folder with git; a dangling link refuses.
  - No variable and no link: the first default folder with git, else the second.
  - A non-executable `usr/bin/git` refuses.
  - `find` returns a Homebrew candidate before the stub, whatever the tools hold.
  - It returns the stub when the tools hold git.
  - It throws `developerToolsMissing` when only the stub is left without tools.
  - It throws `gitNotFound` when even the stub is missing.

  Each test builds its folders, link and stub file in a temporary directory, and passes an injected `DeveloperTools` and candidate list.
- **`swift test --filter BridgeReplyTests`:** the new case's code.
- **`swift test --filter CLITests`:** `CLIError(.developerToolsMissing)`'s message ends with the install line.
- `swift test` passes.

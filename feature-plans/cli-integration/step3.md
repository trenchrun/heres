# Step 3: The CLI

## Goal

`gitview [--commit <rev>] [--file <path>] [path]` is a Swift executable inside the app bundle, replacing `bin/gitview`. It validates the repo, revision and path through GitCore, reports errors with exit codes, and hands an `OpenTarget` URL to its own app.

## Files affected

- `Package.swift`: executable target `gitview-cli` (depends on GitCore) and test target `CLITests` (depends on `gitview-cli`).
- `Sources/GitCore/Values.swift`: the `Revision` value.
- `Sources/GitCore/GitCommand.swift`: the resolve command; `rev-parse` is already an allowed subcommand.
- `Sources/GitCore/GitClient.swift`: `resolveCommit`.
- `Tests/GitCoreTests/ValuesTests.swift`, `GitCommandTests.swift`, `GitClientTests.swift`: their tests.
- `Sources/gitview-cli/main.swift` (new): only runs the CLI and exits with its code.
- `Sources/gitview-cli/CLI.swift` (new): argument parsing, path resolution, app lookup, handoff.
- `Tests/CLITests/CLITests.swift` (new): parsing and path resolution, through `@testable import gitview_cli`.
- `scripts/build.sh`: builds the CLI, puts it at `Contents/Helpers/gitview`, and signs it before the app.
- `scripts/install.sh`: links `~/.local/bin/gitview` to `~/Applications/gitview.app/Contents/Helpers/gitview`.
- `bin/gitview`: deleted.
- `README.md`, `CLAUDE.md`: the CLI usage in Commands. In Architecture, `Sources/gitview-cli`, and GitCore now shared by the app and the CLI.

## Change surface

### GitCore

```swift
/// A revision as the user typed it, validated so git can only read it as one revision: non-empty, at most 256 bytes, no NUL or control characters, no leading `-`.
public struct Revision: Sendable, Hashable {
    public let value: String
    public init(_ raw: String) throws(GitError)
}

/// Prints the full hash of the commit a revision names (tags peeled), or nothing with exit code 1 when it names none.
public static func resolveCommit(_ revision: Revision) -> GitCommand

/// Returns the full hash of the commit a revision names, or nil when it names none.
public func resolveCommit(_ revision: Revision) async throws(GitError) -> CommitHash?

let hash = try await client.resolveCommit(Revision("HEAD~2"))
```

- Command: `rev-parse -q --verify --end-of-options <rev>^{commit}`, with exit codes 0 and 1 allowed. Output: one full hash and a newline, or empty.
- Output that isn't a hash on a line throws `failed`, naming what was expected.
- It is not a `GitRequest`: the page never resolves revisions.

### CLI

```swift
enum CLICommand: Equatable {
    case open(path: String, commit: String?, file: String?)
    case help
}

/// Parses the arguments after the executable name; throws a usage error naming the problem.
static func parse(_ arguments: [String]) throws(UsageError) -> CLICommand

/// Turns a `--file` argument into a path relative to the repo's top level; throws when it is outside the repo or is the top level itself.
static func repoPath(_ argument: String, currentDirectory: URL, root: URL) throws(UsageError) -> RepoPath
```

- **Arguments:**
  - `--commit <rev>`, `--file <path>` and one optional `path` (default `.`), in any order.
  - `-h`/`--help` → `help`.
  - Usage errors (exit 2): an unknown option, a missing option value, a repeated option, a second path, `--file` without `--commit`.
  - A first argument `selection` is reserved for step 5. Until then it is read as a path.
- **`repoPath` rules,** in order:
  1. An absolute argument is taken as is. Otherwise it is joined to the current directory.
  2. `.` and `..` segments are removed lexically.
  3. The longest existing ancestor is resolved with `realpath(3)`, which also gives macOS's on-disk letter case. The remaining components are appended. The file itself may not exist, for example when the commit deleted it.
  4. The result must lie under `root` + `/`. `root` is git's top level, already resolved. Anything else is outside the repo.
- **Run:**
  1. Find git.
  2. Open the repo with `GitClient.open`.
  3. Resolve `--commit`. A nil result is an error: "<rev> doesn't name a commit in <repo name>."
  4. Build `OpenTarget` and open its URL with the app through `NSWorkspace.open(_:withApplicationAt:configuration:)`, activating it.
  - GitCore errors print the `BridgeReply(error)` message, as `AppDelegate` does. Errors exit 1 with `gitview: <message>` on stderr. Success prints nothing.
- **App lookup:**
  1. The executable's real path, symlinks resolved, when it sits at `<x>.app/Contents/Helpers/gitview` and `<x>.app`'s bundle id is `local.gitview`.
  2. Else LaunchServices' app for `local.gitview`.
  3. Else the error "gitview.app wasn't found; install it with scripts/install.sh."

### Build and install

- `build.sh` builds `--product gitview-cli`, copies it to `Contents/Helpers/gitview`, signs it ad hoc, then signs the app.
- `install.sh` keeps its refusal to replace a `~/.local/bin/gitview` that isn't a link.

## Verification

- `swift test`:
  - `Revision` rejections: empty, over 256 bytes, NUL, control character, leading `-`.
  - The resolve command's arguments.
  - `resolveCommit` on the shared temporary repo:
    - `HEAD`, `HEAD~1`, an annotated tag and a 7-character prefix resolve to full hashes;
    - an unknown name, a tree revision (`HEAD^{tree}`) and `HEAD:README.md` give nil.
  - `parse`: each form and each usage error.
  - `repoPath`:
    - a relative path from a subfolder;
    - an absolute path;
    - a current directory reached through a symlink;
    - a differently cased absolute path, on a case-insensitive volume;
    - a file that doesn't exist under an existing folder;
    - `..` leaving the repo;
    - the top level itself.
- `scripts/build.sh debug`, then `codesign --verify --deep --strict build/gitview.app`.
- Without the app, from a terminal:
  - `build/gitview.app/Contents/Helpers/gitview --commit nope .` exits 1 naming the revision;
  - with a folder outside any repo, it exits 1;
  - `--file x` without `--commit` exits 2.
- Launch check (ask first): `build/gitview.app/Contents/Helpers/gitview --commit HEAD~1 --file <a file it changes>` from a subfolder of a temporary repo opens the window with both selected. Quit the app afterwards.
- No CLI test hands off to the app: tests cover parsing and resolution only.

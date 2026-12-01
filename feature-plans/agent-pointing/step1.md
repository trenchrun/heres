# Step 1: Line targets and links in GitCore and the CLI

## Goal

`OpenTarget` and the `heres` command carry diff lines and a background flag, and `heres link` prints the `heres://open` URL for a target instead of opening it. The app accepts the new parameters in step 3. Until then an installed app rejects them with its unknown-parameter alert.

## Files affected

- `Sources/GitCore/Values.swift`: `LineRange`.
- `Tests/GitCoreTests/ValuesTests.swift`: reading, writing and rejecting line ranges.
- `Sources/GitCore/OpenTarget.swift`: `lines` and `background`, their URL parameters, `(` and `)` encoded.
- `Tests/GitCoreTests/OpenTargetTests.swift`: the new parameters.
- `Sources/heres-cli/CLI.swift`: `--lines`, `--side`, `--background`, the `link` subcommand, the shared target checks, activation, usage and help.
- `Tests/CLITests/CLITests.swift`: parsing.

## Change surface

### `LineRange` (GitCore)

```swift
/// Lines `start` to `end` on one side of a diff: `new` numbers them in the commit, `old` in the compared parent.
public struct LineRange: Sendable, Hashable {
    public enum Side: String, Sendable { case old, new }

    public let side: Side
    public let start: Int
    public let end: Int

    public init(side: Side, start: Int, end: Int) throws(GitError)
    /// Reads `<start>[-<end>]`, as `--lines` and the `lines` URL parameter write it.
    public init(_ text: String, side: Side) throws(GitError)
    /// `<start>`, or `<start>-<end>` when they differ.
    public var text: String { get }
}

let lines = try LineRange("40-58", side: .new)
```

- **Text:** one number, or two joined by `-`. Each number is 1 to 9 ASCII digits. No sign, space, comma or other character.
- **Bounds:** 1 ≤ `start` ≤ `end`. Both initializers apply them.
- **Errors:** `invalidRequest(field: "lines", …)`, with one reason for the syntax (naming the form `<start>[-<end>]`, such as `40` or `40-58`) and one for `start` after `end`.

### `OpenTarget`

```swift
public struct OpenTarget: Sendable, Equatable {
    public let folder: URL
    public let commit: CommitHash?
    public let file: RepoPath?
    public let lines: LineRange?
    public let background: Bool

    public init(folder: URL, commit: CommitHash?, file: RepoPath?, lines: LineRange? = nil, background: Bool = false) throws(GitError)
    public init(url: URL) throws(GitError)
    public var url: URL { get }
}
```

- **URL form:** `heres://open?repo=…&commit=…&file=…&lines=40-58&side=new&background=1`, in that order. `lines` and `side` are written together when `lines` is set. `background=1` is written only when true.
- **Reading:**
  - `lines` reads through `LineRange` with `side`, which is `new` when absent.
  - Each rejection is an `invalidRequest` naming the parameter:
    - `side` other than `old` or `new`;
    - `side` without `lines`;
    - `lines` without `file` (the memberwise init too);
    - `background` other than `1`.
  - Unknown and duplicated parameters are rejected as today.
- **Writing:** every value also percent-encodes `(` and `)`, on top of what `URLComponents` encodes, so the URL is one Markdown link destination. Reading decodes them.

### CLI

```swift
/// What the command line asks for.
enum CLICommand: Equatable {
    case open(OpenArguments, background: Bool)
    case link(OpenArguments)
    case selection
    case help
}

/// The target arguments `heres` and `heres link` share, as typed.
struct OpenArguments: Equatable {
    let path: String
    let commit: String?
    let file: String?
    let lines: LineRange?
}
```

**Synopsis** (the usage text):

```
Usage: heres [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]
       heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]
       heres selection
```

**Parsing** (`CLI.parse`):
- `link` as the first argument parses the rest as `heres`'s arguments. `--background` after it is a usage error saying it can't be used with `link`.
- `--lines` parses through `LineRange`; a `GitError` becomes a usage error naming the expected form. `--side` takes `old` or `new`. `--background` takes no value.
- Each option may be given once ("is given more than once", as today). Options and the path come in any order.
- `--lines` requires `--file`, and `--side` requires `--lines`. Each is a usage error, as `--file` without `--commit` is today.
- `-h` or `--help` anywhere shows the help, after `link` too.

**Running:**
- One private builder makes the `OpenTarget` for both commands: today's `open(path:commit:file:)` checks (repo, revision, file) plus `lines`.
- `.open` opens the target's URL with `NSWorkspace.OpenConfiguration.activates` set to `!background`.
- `.link` builds the target with `background: false` and prints `url.absoluteString` and a newline on stdout, exit 0. It neither looks for nor opens the app. Errors exit 1 as `open`'s do.

**Help:** one line each for `--lines` (one line or a range in the file's diff), `--side` (`new`, the default, numbers lines in the commit; `old` numbers them in its parent) and `--background` (updates Heres without bringing it to the front). A paragraph explains that `heres link` prints the URL that opens the same target, for a link to click, and that a folder named `link` opens as `./link`.

## Verification

- `swift test --filter ValuesTests`, `swift test --filter OpenTargetTests` and `swift test --filter ParseTests`, then `swift test`.
- `ValuesTests`, `LineRange`:
  - `40` reads as 40–40 and `40-58` as 40–58. `text` writes them back, and writes `7-7` as `7`.
  - Each of `""`, `0`, `0-3`, `58-40`, `-4`, `+4`, `4-`, `a`, `4,8`, `" 4"`, `"4 "`, `1-2-3` and `1234567890` is rejected, naming `lines`.
  - The memberwise init rejects a start of 0 and an end before the start.
- `OpenTargetTests`:
  - The documented form with `lines`, `side` and `background` reads, and a target with them builds exactly that URL.
  - A URL without `side` reads its lines as `new`.
  - Targets round-trip with old and new lines, a single line, and `background`.
  - Rejections, each naming its parameter: `lines` without `file`, `side` without `lines`, `side=both`, `side=`, `lines=0`, `lines=58-40`, `background=0`, `background=true`, `background=`.
  - `aDuplicatedParameterNamesIt` gains `lines`, `side` and `background`.
  - A folder `/tmp/a (1)` with the file `b (2).txt`: the URL string has no `(` or `)`, and the target round-trips.
- `ParseTests`:
  - `--commit HEAD --file a.txt --lines 40-58` reads new lines 40–58. Adding `--side old` makes them old. `--lines 7` reads 7–7.
  - `--background` sets background; without it, background is false.
  - `link --commit HEAD --file a.txt --lines 3` reads as `.link`. `link` alone links the current folder. `./link` opens a folder named `link`.
  - Usage errors: `--lines` without `--file`, `--side` without `--lines`, `--lines 0`, `--lines 9-3`, `--lines x`, `--side both`, `link --background`. The duplicates test gains `--lines`, `--side` and `--background`.
  - The help test gains `["link", "--help"]`.
  - The existing tests' expected `.open(path:commit:file:)` values move to `.open(OpenArguments(…), background: false)`. The behaviors they check are unchanged.
- In this repo, no launch (`link` never opens the app):
  - `swift run heres-cli link --commit HEAD~1 --file README.md --lines 3-5` prints `heres://open?repo=<this repo's real path>&commit=<HEAD~1's full hash>&file=README.md&lines=3-5&side=new`.
  - `swift run heres-cli link --lines 3` exits 2 with the usage. `swift run heres-cli link --commit no-such-rev` exits 1.

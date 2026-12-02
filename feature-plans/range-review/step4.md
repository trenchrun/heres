# Step 4 — Targets, the CLI, the skill and docs

## Goal

Ranges open from a terminal and from links:
- `heres://open` carries `base`, and the app hands it to the page;
- `heres diff` takes `git diff`'s revision forms and `--merge-base`;
- `heres link diff` prints a commit range's link.

The skill, README and `CLAUDE.md` describe ranges.

## Files affected

- `Sources/GitCore/OpenTarget.swift`: `base`.
- `Sources/GitCore/BridgeReply.swift`: `base` in the `takeNavigation` reply.
- `Sources/heres-cli/CLI.swift`: parsing of the revision forms, `--merge-base` and `link diff`; resolving the ends; the warning; usage and help.
- `Tests/GitCoreTests/OpenTargetTests.swift`, `Tests/GitCoreTests/BridgeReplyTests.swift`, `Tests/CLITests/CLITests.swift`: the tests below.
- `skills/heres/SKILL.md`: ranges.
- `README.md`: the Usage section's `heres diff` and `heres link` lines and descriptions.
- `CLAUDE.md`:
  - Commands: the `heres diff` line gains the revision forms and `--merge-base`, and the `heres link` line gains `heres link diff` with a commit range.
  - Architecture: `heres diff` hands the app an uncommitted or range target.

## Change surface

### `OpenTarget`

```swift
/// The commit the target's commit or uncommitted changes are compared with, in place of the first parent or HEAD; makes the target a range.
public let base: CommitHash?

public init(
    folder: URL, commit: CommitHash?, uncommitted: Bool = false, base: CommitHash? = nil, file: RepoPath?, lines: LineRange? = nil,
    background: Bool = false
) throws(GitError)
```

- `base` must be a full hash of 40 or 64 characters, or the init fails with `invalidRequest` naming `base`, as `commit` does. It requires `commit` or `uncommitted`, failing with "requires a commit or uncommitted".
- The URL parameter `base` joins the accepted set. The URL writes it after `uncommitted` and before `file`, so URLs without it keep their form.
- `BridgeReply.navigation` adds `"base"` when present: `{commit, base?, file?, lines?}` or `{uncommitted: true, base?, file?, lines?}`.
- The app needs no other change: a range target always has a `commit` or `uncommitted`, which already makes `AppDelegate` queue it.

### CLI types

```swift
/// What `heres diff` compares, as typed; an omitted side of `..` or `...` is "HEAD".
enum DiffRevisions: Equatable {
    case uncommitted
    case workingTree(base: String, mergeBase: Bool)
    case commits(base: String, head: String, mergeBase: Bool)
}
```

```swift
/// The arguments of `heres diff` and `heres link diff`, as typed.
struct DiffArguments: Equatable { let revisions: DiffRevisions, file: String?, lines: LineRange? }

/// What a comparison's resolved ends are: `base` with `head`, or with the working tree when `head` is nil.
struct DiffEnds: Equatable { let base: CommitHash, head: CommitHash? }
```

`CLICommand` gains `case linkDiff(DiffArguments)`. `.diff(DiffArguments, background:)` keeps its shape.

### Parsing `heres diff` and `heres link diff`

1. Options are as today: `--file`, `--lines`, `--side` and `--background`, the last refused with `link`. `--merge-base` is a flag given once, and `-h` or `--help` anywhere prints the help.
2. Other arguments starting with `-` are unknown options. All remaining arguments are revisions, at most two.
3. A revision containing `..` is a dotted range. It splits at its first `..`, and a `.` right after makes it `...`. An empty side is `HEAD`, and both sides empty is a usage error.
4. The forms map as follows:

   | Arguments | `DiffRevisions` |
   |---|---|
   | none | `.uncommitted` |
   | `<rev>` | `.workingTree(base: rev, mergeBase: false)` |
   | `--merge-base <rev>` | `.workingTree(base: rev, mergeBase: true)` |
   | `<a> <b>` or `<a>..<b>` | `.commits(base: a, head: b, mergeBase: false)` |
   | `<a>...<b>` or `--merge-base <a> <b>` | `.commits(base: a, head: b, mergeBase: true)` |

5. Usage errors (exit 2):
   - a third revision;
   - a dotted range beside a second revision;
   - `--merge-base` with no revision or with a dotted range, or given twice.
6. `heres link diff` accepts `.commits` only. Without revisions, or with a working-tree form, it fails with the usage error "heres link diff needs a range between two commits, such as main...feature: uncommitted changes get no links, since their lines move".
7. `heres link <path>` and `heres link ./diff` are unchanged. `heres link diff` now means a range link.

### Resolving the ends

```swift
/// Resolves a comparison's ends, or returns nil for the uncommitted changes against HEAD; reports a choice among merge bases through `warn`.
static func resolveEnds(
    _ revisions: DiffRevisions, repoName: String,
    resolve: (String) async throws(CLIError) -> CommitHash?,
    mergeBases: (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash],
    warn: (String) -> Void
) async throws(CLIError) -> DiffEnds?
```

- **Resolving a revision:** each typed revision goes through `Revision` and `GitClient.resolveCommit`. One that names no commit fails with "`<rev>` doesn't name a commit in `<repo>`.", today's message for `--commit`.
- **The merge base:**
  - For `.workingTree(mergeBase: true)` it is the merge base of `rev` and `HEAD`. For `.commits(mergeBase: true)` it is the merge base of `a` and `b`.
  - Without one, it fails with "`<a>` and `<b>` have no merge base.", with `HEAD` as `<b>` for the working-tree form.
  - With several, it uses the first and warns "warning: `<a>` and `<b>` have several merge bases; using `<full hash>`." The command prints the warning on stderr after `heres: `, and still exits 0.
- **The target:**
  - `.commits` gives `OpenTarget(commit: head, base: base, …)`.
  - `.workingTree` gives `OpenTarget(commit: nil, uncommitted: true, base: base, …)`.
  - `.uncommitted` gives today's target.
- `--file` resolves against the current directory as today.

```swift
let ends = try await resolveEnds(arguments.revisions, repoName: client.repo.name, resolve: resolve, mergeBases: mergeBases, warn: { printError("heres: \($0)") })
```

### Usage and help

The usage line becomes:
```
heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]
```
and a new line follows the `heres link` line:
```
heres link diff (<a> <b> | <a>..<b> | <a>...<b>) [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new]
```

The help's `heres diff` paragraph gains the forms:
- the working tree against a revision;
- two commits;
- `...` from the merge base;
- `--merge-base`;
- an omitted side meaning HEAD;
- the window listing the range's commits beside the combined changes;
- `--side old` numbering lines in the base.

The `heres link` paragraph gains `heres link diff` for a range between two commits.

### Skill

- The description and introduction add ranges of commits.
- Linking adds `heres link diff <a>...<b> [--file …] [--lines …]` for a range between two commits. Working-tree ranges get no links, like the uncommitted changes.
- The `heres diff` section covers ranges. It gains the forms and when to use each:
  - `<base>...HEAD` for a branch's commits;
  - `--merge-base <base>` for a branch's work including uncommitted changes, after the base branch moved on;
  - `<rev>` for the working tree against exactly that revision.
  - It also says that the window lists the range's commits, that `--side old` numbers lines in the base, and what the notices are.
- Reading the selection gains `range`:
  - `parent` is the base, and `commit` the head, or `uncommitted` true for the working tree.
  - The commits come from `git log <parent>..<commit>` (or `..HEAD`), and the diff from `git diff <parent> <commit> -- <path>` (or `git diff <parent> -- <path>`).
  - The `uncommitted` bullet says `parent` is HEAD or a range's base.
- Limits name ranges among what Heres shows.

## Verification

Tests to add:
- **`OpenTargetTests`:**
  - A commit range's and a working-tree range's documented URL forms, read and written.
  - A target without `base` keeps its form.
  - Rejections, each naming `base`: a `base` without `commit` or `uncommitted`, an abbreviated or uppercase `base`, a repeated `base`. The same rules hold in the memberwise init.
- **`BridgeReplyTests`:** the navigation reply of each kind of range holds `base`.
- **`CLITests`:**
  - Parsing: every row of the forms table; empty sides as `HEAD` (`main..`, `..main`, `main...`); each usage error; `-h` with revisions; `link diff` with each commit form, file and lines; `link diff` alone, with `<rev>` and with `--merge-base <rev>` as the usage error; `link diff a..b --background` refused.
  - `resolveEnds`, with stub `resolve` and `mergeBases`:
    - each form gives the expected ends;
    - `...` and `--merge-base` ask for the right pair's merge bases;
    - a revision naming no commit, and no merge base, fail with the messages above;
    - several merge bases use the first and warn once with the message above;
    - `.uncommitted` gives nil without calling either stub.

Tests retired or updated, because `heres diff` is redesigned:
- `ParseTests.diffWithAnArgumentIsAUsageError` is retired. A positional argument of `heres diff` is now a revision; the form tests cover `heres diff x`.
- `ParseTests.theUsageAndHelpDescribeDiff` is updated: it expects the new usage line and keeps the help's `./diff` sentence.
- The file's `diff(…)` helper builds `DiffArguments` with `.uncommitted`. The existing `heres diff` option tests keep their expectations.

Commands:
- `swift test --filter OpenTargetTests`, `swift test --filter BridgeReplyTests` and `swift test --filter CLITests`, then `swift test` and `node --test 'web/test/**/*.test.js'`.
- In this repo, `swift run heres-cli link diff HEAD~3...HEAD --file README.md` prints a URL with `commit` and `base`. `swift run heres-cli link diff HEAD~1` exits 2 with the usage error.

Launches, asked first, after `scripts/build.sh` and `scripts/install.sh`. The scratch repo has a `main` branch, a `feature` branch two commits ahead with uncommitted edits, and a criss-cross pair:
- `heres diff main...feature --file <f> --lines <n>-<m>`: the range opens with its commits, and the lines are selected.
- `heres diff --merge-base main` on `feature`: the working-tree range opens. An edit refreshes the diff, and a commit adds a row to the log while the combined changes stay.
- `heres diff` with a range open: the range closes and the Uncommitted mode opens.
- A `heres link diff` URL clicked in the terminal (Ghostty) opens the range in the foreground.
- `heres diff x...y` on the criss-cross pair prints the warning and opens.
- `heres selection` while the combined changes show prints `range: true`, with `parent` the base.

Skill review: read `skills/heres/SKILL.md` against the behaviour above.

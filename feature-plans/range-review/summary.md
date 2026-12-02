# Range review — plan summary

## Goal

Review a range of commits at once, such as an agent's branch against `main`: the commits in the range, plus the combined changed files and diffs between its two ends. `heres diff` with revisions opens it from a terminal, and `heres link diff` prints a link to it.

## Scope

- **Two kinds of range:**
  - **Commit range:** from a base commit to a head commit. The ends are resolved to full hashes when it opens and stay fixed.
  - **Working-tree range:** from a base commit to the working tree. It stays live as files change, as the Uncommitted mode does.
- **`heres diff` revision forms,** following `git diff`:
  - `heres diff <a> <b>` and `heres diff <a>..<b>`: a commit range from `a` to `b`.
  - `heres diff <a>...<b>` and `heres diff --merge-base <a> <b>`: a commit range from the merge base of `a` and `b` to `b`.
  - An omitted side of `..` or `...` is HEAD. `..` and `...` alone are usage errors.
  - `heres diff <rev>`: a working-tree range from `rev`.
  - `heres diff --merge-base <rev>`: a working-tree range from the merge base of `rev` and HEAD.
  - `heres diff` alone is unchanged: the uncommitted changes against HEAD.
  - `--file`, `--lines`, `--side` and `--background` work as today. `--side old` numbers lines in the base, and `new` in the head or the working tree.
  - Errors: a revision that names no commit fails with "`<rev>` doesn't name a commit in `<repo>`." Ends without a merge base fail with "`<a>` and `<b>` have no merge base." Ends with several merge bases use the first, as `git diff` does, and print a warning naming it on stderr.
- **`heres link diff <commit range> [--file …] [--lines …] [--side …]`** prints the commit range's `heres://open` URL. A working-tree range, or `heres link diff` alone, is a usage error: uncommitted changes get no links, since their lines move. A folder named `diff` is linked as `heres link ./diff`.
- **URL:**
  - `heres://open` gains `base=<full hash>`, which requires `commit` or `uncommitted`.
  - A commit range is `commit=<head>&base=<base>`. A working-tree range is `uncommitted=1&base=<base>`.
  - `takeNavigation` gains `base`.
- **The window, while a range is open:**
  - **Toolbar:** the range replaces the branch selector. It shows:
    - the ends: a branch or tag pointing at each, else its short hash, with "working tree" as the head of a working-tree range;
    - a toggle for the combined changes, with the number of commits;
    - a close button.
  - **Log:**
    - It lists the range's commits: `base..head`, or `base..HEAD` for a working-tree range, which reloads as HEAD moves.
    - The graph is drawn as for a branch scope: parents outside the range draw to the bottom edge.
    - An empty range says "No commits in this range". The 50,000-commit cap applies.
  - **Combined changes:** shown in the details, files and diff panes, as in the Uncommitted mode, with the log's selection drawn inactive.
    - Details: the heading "Range", where it runs from and to (each end's short hash and the refs pointing at it, or the working tree), and "N commits · M changed files". A working-tree range adds untracked and conflicted counts.
    - Files: the tree without a parent selector, or "No changes in this range".
    - Diff: as for a commit.
    - A working-tree range refreshes as the Uncommitted mode does: on working-tree, index and ref changes, on focus and with ⌘R. It keeps the selected file, the scroll position and the shown diff.
    - A working-tree range shows untracked files, as the Uncommitted mode does. A path the base has, which is untracked in the working tree but not in the index, shows twice: deleted and untracked. The Uncommitted mode already does the same after `git rm --cached`.
    - In a partial clone, a commit range's combined changes offer Download, which fetches what comparing the base with the head needs.
  - **Choosing a commit** in the log shows that commit and keeps the range open. The toggle shows the combined changes again.
  - **The Uncommitted toggle and ⌘U** show the uncommitted changes against HEAD and keep the range open.
  - **Closing** the range returns the log to the branch selector's scope, keeping its selected commit when that scope has it, and shows that commit.
  - **Follow HEAD:**
    - While the combined changes show, it neither selects a commit nor leaves them.
    - While a commit is shown, it works as today within the range's log.
  - **Opening a target while a range is open:** a range target replaces the open range. A target without a base (`heres --commit`, `heres diff`, a commit link) closes the range first.
  - A range isn't remembered. The saved branch scope doesn't change, and new windows and launches open without a range.
  - With a file and lines in the target, the window selects them in the combined diff. It shows a notice when the range has no changes, when it doesn't change the file, and when the lines aren't all in the diff.
- **Selection and Send:** the report gains `range`, true while the combined changes show:
  - for a commit range, `commit` is the head, `parent` the base and `uncommitted` false;
  - for a working-tree range, `commit` is null, `parent` the base and `uncommitted` true.
  - `range` is false everywhere else. A report with `range` true needs a commit `parent`, and a `commit` or `uncommitted`.
  - Files without `range` read it as false. The state file stays version 1.
- **Skill and docs:**
  - The skill's `heres diff` section gains the revision forms and when to use each. `...` reviews a branch's commits. `--merge-base <rev>` reviews a branch's work including uncommitted changes, even after the other branch moved on.
  - Linking gains range links. Reading the selection gains `range` and `parent` as the base.
  - README and `CLAUDE.md` commands are updated. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Picking or changing a range in the app, such as ⌘-clicking a second commit or a compare menu.
- Marking the range within the full graph.
- Commit ranges that follow a branch as it moves. Their ends are fixed when opened; a working-tree range follows HEAD.
- Showing the revisions as typed, or that a base is a merge base. The window shows each end's hash and the refs pointing at it now.
- Paths limiting a range (`git diff a b -- <path>`) and `-C <path>`.
- Combined diffs of merges (`git diff a b c`, `--cc`).
- Links to working-tree ranges.
- Download for a working-tree range in a partial clone, as for the uncommitted changes.
- A menu command or shortcut for the range's toggle or close button.

## Approach

1. **Reads.** Verified on Apple git 2.39.5 in scratch repos:
   - **Merge bases:** `merge-base --all --end-of-options <a> <b>` prints one full hash per line, best first, and exits 1 without output for unrelated histories. On a criss-cross merge it printed two, and `git diff x...y` warned and used the first.
   - **Range log:** `log` with today's format and cap over `--end-of-options <head or HEAD> ^<base> --`. To an unborn HEAD it is empty, without running `log`, as the `head` scope is today.
   - **Commit range:** its combined changes reuse the `changes`, `fileDiff`, `blobs` and `download` requests, with the base as `parent`.
   - **Working tree against a base:** the `uncommitted` request gains an optional `base`. It runs today's `status` and `diff-index` against the base, and adds `diff-tree -r -z --name-only --no-renames <base> <HEAD or the empty tree>`, the paths HEAD changes since the base.
     - The list keeps the diff-index entries whose path status lists as tracked, or diff-tree lists, and that have a numstat entry. Status's untracked paths follow.
     - Checked against these cases: a touched file has a raw entry and no numstat. A file reverted to the base's content is listed by status and diff-tree, without numstat. A mode-only change gets numstat `0 0`, a submodule pointer change `1 1`, and a conflicted file the base lacks shows as `A` with its markers. The result matches `git diff <base> --stat` for tracked files.
     - The path filter is needed because diffs run with Git LFS's filter off. Against its pointer, a touched but unchanged LFS file gets line counts (checked with a stand-in filter); status, which keeps the filter, doesn't list it.
   - `merge-base` joins GitCore's allowed subcommands. Every new command is a read and runs with transports disallowed, and none touches the index.
2. **Bridge contract.**
   - `log {scope: "range", base, head?}`; without `head`, the log runs to HEAD.
   - `uncommitted {base?}` → `{head, status, diffIndex, treeDiff?}`, with `treeDiff` only when `base` is given.
   - `takeNavigation` → `{commit, base?, file?, lines?}` or `{uncommitted: true, base?, file?, lines?}`.
   - `setSelection` and `sendSelection` gain `range`.
3. **Page.**
   - Pure modules hold the logic:
     - `parseUncommitted` applies the base rule when `treeDiff` is present;
     - the new `range.js` decides the toolbar's label and the details summary;
     - `followTarget` holds still while the combined changes show.
   - The range is page state beside the Uncommitted mode. The window shows one of a commit, the uncommitted changes or the range's combined changes.
   - A working-tree range loads its changes only while its combined changes show. The Uncommitted toggle's count keeps loading as today.
4. **CLI.** Parsing yields a typed diff target: the uncommitted changes, a working-tree range or a commit range, with a merge-base flag. Resolution runs `resolveCommit` and `mergeBases` through GitCore. `heres link diff` reuses `heres diff`'s parsing and accepts commit ranges only.
5. **Fixtures.** `make-fixtures` records three ranges on `ScriptedRepo`, whose commits it finds by subject:
   - the commit range from "Rename util" (tag `v0.1`) to main's tip: 15 commits with merges, an octopus merge, binary, LFS, mode, large and empty files, and a tail to the base;
   - the working-tree range from the same base, where `README.md`, reverted to the base's mode, drops out;
   - an empty range from main's tip to itself.

   Existing entries don't change.

## Dependencies

None new. Swift 6.1.2, Node 24, macOS 14. git ≥ 2.31 at runtime (unchanged); `merge-base --all` and `diff-tree --name-only` long predate it. Tests use the existing stand-in `lfs` filter driver, not git-lfs.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| The range's log | Filtered to the range, which stays open: commit by commit plus the combined changes, as a pull request shows them (chosen) | — |
| Picking a range in the app | CLI and links only (chosen). The terminal is the way in, and agents drive it | Users wanting to compare from the app: ⌘-click a second commit |
| How the report names a range | A `range` boolean beside `commit` and `parent` (chosen) | — |
| Range links | `heres link diff`, for commit ranges only (chosen) | — |
| Untracked files in a working-tree range | Shown, as in the Uncommitted mode, so an agent's new files are part of the review | Wanting exactly `git diff <rev>`'s set |
| Several merge bases | The first, with a warning on stderr, as `git diff a...b` does | — |
| Commit-range ends | Fixed when opened: links stay stable, and `heres diff --merge-base main` covers live review | Wanting a branch followed: carry ref names in the URL |
| `--merge-base` | Included. It is git's form for a branch's work, uncommitted changes included, after the other branch moved on, and it costs one merge-base call | — |
| The toolbar's ends | A branch or tag pointing at the end, else its short hash: the hash stays true when names move | — |
| Follow HEAD with the combined changes shown | Holds still: a commit doesn't change a commit range, and a working-tree range already includes it | — |
| A target without a base while a range is open | Closes the range: a target replaces what the window shows | — |

## Risk and rollback

- **Read-only guarantee:** `merge-base`, `log` and `diff-tree` only read, with transports disallowed. Integration tests check that the `uncommitted` request with a base leaves `.git/index` byte-identical with no `index.lock`, and that its diffs never run the stand-in `lfs` filter.
- **Cost:**
  - While a working-tree range's changes show, each refresh adds `status`, `diff-index` and `diff-tree` beside the toggle's count, about 30 ms more in a small repo.
  - A range between distant commits can list thousands of files, as a large commit does.
- **Version skew:**
  - An older app opening `base=` shows its "not a parameter this version of Heres supports" alert.
  - An older `heres` fails `heres diff main` with "unexpected argument", and treats `heres link diff` as a folder named `diff`.
  - The selection file stays version 1, and older readers ignore `range`.
- **Changed meanings:** `heres link diff` now links a range, and `heres diff <x>` resolves `x` as a revision. Folders named `diff` are reached as `./diff`.
- **Skill ahead of the command:** the skill links into the checkout. Run `scripts/install.sh` after merging.
- **Stored state:** none new. Opening a range doesn't change the saved branch scope.
- **Rollback:** revert the steps' commits. Nothing to migrate.

## Step index

Expected size: about 1,800 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore reads: the `merge-base` subcommand and `mergeBases`, `LogScope.range` and its log, the `uncommitted` request against a base (`changedPaths`), bridge decoding, an orphan-branch helper in RepoBuilder | — | `swift test`: argument building, decoding and rejections; integration on temporary repos: merge bases (one, a criss-cross, unrelated), a range log and one to an unborn HEAD, the base request's outputs, `.git/index` untouched, the stand-in `lfs` filter never run by its diffs; `swift run make-fixtures` leaves the fixtures unchanged |
| 2 | The page's data: the three ranges in the fixtures, `parseUncommitted` with `treeDiff`, `range.js`, `followTarget`'s range rule, the mock bridge's `navigate=…&base=…` | 1 | `swift run make-fixtures` (existing entries unchanged); `node --test` |
| 3 | The range in the page: the toolbar's range, the range log, the combined changes for both kinds, choosing commits, the Uncommitted toggle, closing, Follow HEAD, range targets with files and lines, Download, the report and Send with `range` (`SelectionReport` in Swift) | 2 | `node --test`; `swift test` (report coding and validation); mock-mode review in Safari of each state |
| 4 | Targets and the CLI: `base` in `OpenTarget` and `takeNavigation`, `heres diff`'s revision forms and `--merge-base`, merge-base warnings, `heres link diff`, help; the skill, README and `CLAUDE.md` | 1, 3 | `swift test` (URL reading, writing and rejections, navigation reply, parsing and errors); `swift run heres-cli link diff …`; launches, asked first, of each form on a scratch repo; skill review |

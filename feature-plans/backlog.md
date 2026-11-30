# Plan backlog

Features agreed on but not planned yet, in the order they are to be planned. Each gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

Both plans below are reached from one CLI subcommand, `gitview diff`, which follows `git diff`'s argument forms: with no revisions it shows the uncommitted changes (`working-tree`); with revisions it compares them (`range-review`).

## working-tree

**Goal.** Show uncommitted changes and keep them updated live, for example to watch an agent's work in progress. `gitview diff` opens them from a terminal.

**Depends on:** `cli-integration`. Plan it first.

**Decided:** the uncommitted changes are staged, unstaged and untracked changes against HEAD, shown as one set (like JetBrains' Local Changes), not split into staged and unstaged.

**Known starting points:**
- **Out of scope until now.** v1 left out the working tree and the index (`log-viewer/summary.md`).
- **No index writes.** Status and working-tree diffs must not refresh or lock the index. The runner already sets `GIT_OPTIONAL_LOCKS=0` (`Sources/GitCore/GitRunner.swift:18`), and every command passes `core.fsmonitor=false`. Verify in a scratch repo that each new command leaves `.git/index` untouched.
- **Likely commands:** `status --porcelain=v2 -z` (or `diff-files` and `diff-index`) for the file list, `diff HEAD` for patches, and untracked files diffed as all-added. Each is a new subcommand in GitCore's allowed set.
- **Refresh.** FSEvents today watches only the git dirs. Changes in the working tree need their own watcher, debounced, with ignored paths and large repos in mind.
- **CLI.** `gitview diff` opens the window of the current directory's repo on its uncommitted changes. It is the CLI's second subcommand after `selection`, so a folder named `diff` opens as `gitview ./diff`. Its positional arguments are revisions (`range-review`), so it can't take the repo path as `gitview [path]` does. It reaches the app as a new `OpenTarget` URL parameter: `OpenTarget` rejects parameters it doesn't know, so the parameter must be added there.
- **Selection and skill.** The selection report needs a way to say "uncommitted" in place of a commit. The skill gains a section on `gitview diff`.

**Questions to settle:**
- Whether the uncommitted changes appear as a pseudo-commit row at the top of the log or as a mode of their own.
- How a file is selected from the CLI: `--file <path>` as with `--commit`, or `-- <path>` as with `git diff`.
- Whether `gitview diff` also takes the repo as an option (such as `-C <path>`, as git does), or only uses the current directory.
- How large or binary untracked files show.
- Merge-conflict states and submodules.
- How Follow HEAD interacts with the uncommitted changes.

## range-review

**Goal.** Review a range of commits at once, such as an agent's branch against `main`: the commits in the range, plus the combined changed files and diffs between its two ends. `gitview diff` with revisions opens it from a terminal.

**Depends on:** `working-tree`, for the `gitview diff` subcommand and for comparing the working tree with a revision.

**Known starting points:**
- **CLI and skill.** `gitview diff` takes `git diff`'s revision forms: `<a> <b>` and `<a>..<b>` compare two revisions, `<a>...<b>` compares `<b>` with the merge base of `<a>` and `<b>`, and a single `<rev>` compares the working tree with `<rev>`. Each end resolves with `GitClient.resolveCommit`. A range reaches the app as new `OpenTarget` URL parameters. The skill gains a section on ranges.
- **Diffs.** The existing `changes` and `fileDiff` requests already compare a commit against any `Parent.commit`, so a range's combined diff can reuse them with the base as the parent.
- **Log.** The range's log needs a new `LogScope` case (`log <base>..<head>`).
- **Three-dot ranges** need `merge-base`, a subcommand not yet in GitCore's allowed set.

**Questions to settle:**
- Whether the log filters to the range or highlights it within the full graph.
- Where the combined diff shows: a compare mode of the details and files panes, or a pane of its own.
- Whether a range can be picked in the UI (for example by selecting two commits), or only from the CLI.
- How `gitview selection` reports a range.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context.

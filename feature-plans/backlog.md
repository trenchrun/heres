# Plan backlog

Features agreed on but not planned yet, in the order they are to be planned. Each gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## range-review

**Goal.** Review a range of commits at once, such as an agent's branch against `main`: the commits in the range, plus the combined changed files and diffs between its two ends.

**Depends on:** `cli-integration`.

**Known starting points:**
- **CLI and skill.** `gitview --range <a>..<b>` resolves both ends with `GitClient.resolveCommit`. It reaches the app as a new `OpenTarget` URL parameter: `OpenTarget` rejects parameters it doesn't know, so the parameter must be added there. The skill also gains a section on ranges.
- **Diffs.** The existing `changes` and `fileDiff` requests already compare a commit against any `Parent.commit`, so a range's combined diff can reuse them with the base as the parent.
- **Log.** The range's log needs a new `LogScope` case (`log <base>..<head>`).
- **Three-dot ranges** need `merge-base`, a subcommand not yet in GitCore's allowed set.

**Questions to settle:**
- Two-dot or three-dot by default. Three-dot (changes since the branch forked, like a pull request) is the likely default.
- Whether the log filters to the range or highlights it within the full graph.
- Where the combined diff shows: a compare mode of the details and files panes, or a pane of its own.
- Whether a range can be picked in the UI (for example by selecting two commits), or only from the CLI.
- How `gitview selection` reports a range.

## working-tree

**Goal.** Show uncommitted changes (staged, unstaged and untracked) and keep them updated live, for example to watch an agent's work in progress.

**Depends on:** `cli-integration`. Plan it after `range-review`.

**Known starting points:**
- **Out of scope until now.** v1 left out the working tree and the index (`log-viewer/summary.md`).
- **Read-only.** Status and working-tree diffs must not refresh or lock the index. The runner already sets `GIT_OPTIONAL_LOCKS=0` (`Sources/GitCore/GitRunner.swift:18`), and every command passes `core.fsmonitor=false`. Verify in a scratch repo that each new command leaves `.git/index` untouched.
- **Likely commands:** `status --porcelain=v2 -z` (or `diff-files` and `diff-index`) for the file list, `diff` and `diff --cached` for patches, and untracked files diffed as all-added. Each is a new subcommand in GitCore's allowed set.
- **Refresh.** FSEvents today watches only the git dirs. Changes in the working tree need their own watcher, debounced, with ignored paths and large repos in mind.
- **CLI, selection and skill.** The CLI flag `--uncommitted` maps to an `OpenTarget` parameter. The selection report needs a way to say "uncommitted" in place of a commit. The skill also needs a section.

**Questions to settle:**
- Whether staged and unstaged changes appear as one pseudo-commit row at the top of the log or as two.
- Whether untracked files show, and how large or binary ones show.
- Merge-conflict states and submodules.
- How Follow HEAD interacts with the pseudo-commit row.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context.

# Clean Up lists worktrees whose upstream is gone — plan summary

## Goal

Clean Up lists a linked worktree whose branch's upstream is gone, but which isn't merged into the base, under Check first. It is unticked and shows how many of its commits the base lacks, as Check first already does for branches. Today Clean Up leaves such a worktree out, and leaves its branch out with it. The common case is a squash-merged branch that was never rebased: when another pull request changed one of its files on the base first, the content check finds no base commit that matches the branch. The overview then shows no merged state.

## Scope

- **A new kind of worktree candidate.** A linked worktree is listed with the reason `upstreamGone` when all of these hold:
  - it has a branch, and that branch's upstream is gone;
  - it isn't merged into the base by ancestry or by content (a merged one keeps today's `merged` reason, ticked);
  - it is unlocked, has no uncommitted changes, its folder is present and its reads didn't fail;
  - it isn't the main worktree.
- **Its count.** The reason carries the branch's upstream ref and the number of HEAD's commits the base lacks, which is the overview's `ahead`. The count is null without a base.
- **Without a base.** Such worktrees are listed too, without a count, as gone-upstream branches already are.
- **Its branch.** Once the worktree is listed, Clean Up no longer leaves out its branch for being checked out in a kept worktree. The branch takes the worktree's reason, upstream and count, as the branch of a merged worktree already takes its merged state, so Clean Up doesn't check it again.
- **The overlay.** The worktree shows under Check first, unticked, with the detail `<branch> · Upstream <upstream> is gone · <n> commits not in <base>`, plus the session note when a Claude Code session is open in it. Its branch shows under Check first, disabled until the worktree is ticked ("Removed only with <worktree>"). Once the worktree is ticked, the branch is enabled but stays unticked. The shown worktree is listed disabled, with the existing reason.
- **The `cleanupCandidates` reply.** Every worktree entry gains `upstream` and `unmerged`, null unless its reason is `upstreamGone`.
- **Fixtures.** The scripted worktree `z` gets a gone upstream, so the recorded candidates and mock mode show the new case.
- **Docs.** `docs/cli.md` (Clean Up…) adds these worktrees to Check first and to the no-base case.

## Out of scope

- Better squash-merge detection. The only exact test is `merge-tree --write-tree`, which writes objects to the repository.
- The overview's Remove button and the `remove` hint for these worktrees. Remove stays limited to merged worktrees, so agents running the hints never remove a worktree with unmerged commits.
- Ticking these worktrees by default.
- Unmerged worktrees whose upstream is live, or which have no upstream, and detached worktrees.
- Cleanup from the CLI or MCP.

## Approach

1. **GitCore** (`Sources/GitCore/CleanupCandidates.swift`):
   - `CleanupWorktree.Reason` gains `upstreamGone(upstream:unmerged:)`.
   - `cleanupCandidates()` already reads the full overview (`:75`) and every branch's tip, upstream and gone state (`:84`, `for-each-ref … refs/heads`). It reads the tips before choosing the worktrees, which today come only from the overview's hints (`candidate`, `:151`). For a worktree with no hint, the new rule above applies. The upstream ref comes from the branch tips, and the count is `comparison.ahead`.
   - Clean Up's exclusion of branches checked out in a kept worktree (`:80`) then lets the branch through. Its reason is taken from the worktree, as merged worktrees' reasons already are (`:92`).
   - No new git command runs.
2. **The page** (`web/js/cleanup.js`): `worktreeItem` (`:81`) places `upstreamGone` worktrees under Check first, unticked, and builds their detail with the existing `goneText`. `branchItem`, `toggleItem` and the view already handle a Check-first worktree's branch, because worktrees with a session work the same way today.
3. **Fixtures**: `Sources/RepoBuilder/ScriptedRepo.swift` configures `branch.z.remote`/`branch.z.merge` to `origin/z`, which doesn't exist. The `z` worktree is already clean and one commit ahead of `origin/main`, and isn't merged. This adds no commits, refs or worktrees, so the log and the worktree list stay as recorded. Only z's upstream and tracking lines, its overview note and the candidates change.

## Dependencies

None.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Should ticking the worktree tick its branch? | No. The branch stays unticked, as a Check-first worktree's branch does today, because deleting it drops commits the base lacks | Wanting one tick to remove both |
| Should such worktrees be listed without a base? | Yes, without a count, as gone-upstream branches are | — |
| Should the overview offer Remove for them? | No (out of scope); Clean Up's Check first is where unmerged work gets a second look | Users reaching for Remove first |

## Risk and rollback

- **What Heres changes:**
  - Clean Up can now remove a worktree whose commits aren't in the base. Removing it deletes the folder, git-ignored files included, as any removal does. Its commits stay on its branch.
  - Losing those commits takes a second, separate tick on the branch, which is disabled until the worktree is ticked. Clean Up then shows the deleted branch's tip, so it can be recreated. This is the risk Check-first branches already carry.
  - `git worktree remove` still runs without `--force`, so git refuses a worktree that got dirty after the list was read. The existing HEAD, lock and shown checks still run (`WorktreeCleanup.swift:56`).
- **Read-only guarantee:** the candidates read the same commands as before, and nothing writes outside the existing Clean Up action.
- **Stored preferences:** none.
- **What could break:**
  - Web code that assumes every worktree candidate is `merged` or `folderMissing`. `cleanup.js`'s `mergedText` would fail on a null `merged`, so the GitCore and page changes ship together.
  - Web tests whose expectations read z's upstream or tracking line.
- **Rollback:** revert the pull request. Nothing is stored or migrated.

## Step index

| Step | Title | Depends on | Verified by |
|---|---|---|---|
| 1 | Gone-upstream worktrees in GitCore's candidates, the overlay, the scripted `z` and the docs | — | `swift test --filter CleanupCandidatesTests`; `swift run make-fixtures`; `node --test 'web/test/**/*.test.js'`; `swift test`; mock-mode review of the overlay on the scripted fixture; a launch, asked first, cleaning up a scratch repo's squash-merged worktree |

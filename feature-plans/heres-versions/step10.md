# Step 10 — Get back without commits

## Goal

Get this version back works in a folder's history and in a repository without commits. Heres records the files as a version first, restores the chosen version, and records the result, so nothing is set aside in a stash. Undo restores the version recorded before, while the files are still what Get back left. Repositories with commits keep today's stash and Undo.

## Files affected

- `Sources/GitCore/VersionActions.swift`:
  - `getBack` and `undoGetBack` take the kept path in a history, or while HEAD is unborn, instead of refusing;
  - `UndoGetBack` gains the kept form.
- `Sources/GitCore/KeptVersions.swift`: three triggers, and `currentTree()`.
- `Sources/GitCore/GitCommand.swift`: `readTree(_:index:)`, and `restore` with a temporary index.
- `Sources/Heres/Bridge.swift`: the Undo ledger holds the kept form; the page's reply names no stash.
- `web/js/version-actions.js`: the kept path's notices.
- `web/js/kept-versions.js`: the new triggers' texts in the timeline card.
- `web/js/words.js`: those texts in both vocabularies.
- `web/js/bridge.js`: `?getBackReply=kept`.
- `Tests/GitCoreTests/VersionActionsTests.swift`, `Tests/GitCoreTests/GitCommandTests.swift`.
- `web/test/version-actions.test.js`, `web/test/kept-versions.test.js`, `web/test/words.test.js`, `web/test/bridge.test.js`.
- `docs/development.md`: `?getBackReply=kept`.

## Change surface

**Triggers.** `VersionTrigger` gains `beforeGetBack`, `gotBack` and `undoneGetBack`. `parseVersions` accepts them. The timeline card says:

- "Before getting back the version from <time>";
- "After getting back the version from <time>";
- "After undoing getting a version back".

**Types:**

```swift
public enum UndoGetBack: Sendable, Equatable {
    case stash(head: CommitHash, scope: GetBackScope, status: String, stash: CommitHash?)
    case kept(scope: GetBackScope, before: CommitHash, after: CommitHash)
}

extension GitClient {
    /// The tree of the worktree's files as recording would take them, written with a temporary index; writes objects only.
    func currentTree(temporaryFolder: URL) async throws(GitError) -> String
}
```

The existing `UndoGetBack` struct becomes the `stash` case's fields. Its callers change with it, and their behavior doesn't.

**New action builders:**

| Builder | Command |
|---|---|
| `readTree(_:index:)` | `read-tree <tree>`, with `GIT_INDEX_FILE` |
| `restore(from:path:index:)` | as `restore(from:path:)`, with `GIT_INDEX_FILE` |

**The kept path, when the client is a history or HEAD is unborn:**

1. **Check.** Run today's checks: the source exists, the file rules, and ignored files where the version writes. The HEAD checks are skipped.
2. **Ask.** As today: always for the whole folder; for a file when an agent works in the worktree or the file changed since the newest version.
3. **Record before.** `recordVersion(trigger: .beforeGetBack)`. When nothing changed, `before` is the newest version.
4. **Restore.**
   - In a history, use its own index. It equals `before` after step 3, so files the source lacks are removed.
   - In an unborn repository, use a temporary index filled with `readTree(before)`, so the user's index doesn't change.
5. **Record after.** `recordVersion(trigger: .gotBack)` gives `after`. When the result equals `before`, there is no Undo, and the notice says the files were already as in that version.
6. **Return.** `GetBackResult` with no stash name and `UndoGetBack.kept(scope, before, after)`.

**Undo, on the kept path:**

1. Refuse, changing nothing, when `currentTree()` (or the file's entry in it) differs from `after`'s. The notice says the files changed since, and that the earlier files are the version from <time> in the timeline.
2. Restore `before` as step 4 restores.
3. Record `undoneGetBack`.

**Bridge reply.** It's unchanged in shape. `stashName` is null on the kept path, and the ledger keeps the kept form under the same id.

**Notices** (`version-actions.js`):

- After Get back: "Got back the version from <time>. Your files as they were are kept as a version." It carries Undo.
- After Undo: "Your files are back as they were."

## Verification

Write the tests first. `swift test --filter VersionActionsTests` and `--filter GitCommandTests`; `node --test web/test/version-actions.test.js web/test/kept-versions.test.js web/test/words.test.js web/test/bridge.test.js`; then `swift test` and `node --test 'web/test/**/*.test.js'`.

- **In a history,** on temporary folders:
  - getting back the whole folder removes files the version lacks, restores changed ones, and records `beforeGetBack` and `gotBack`;
  - getting back one file changes only it;
  - Undo restores the earlier files and records `undoneGetBack`;
  - Undo is refused after an edit, changing nothing;
  - Get back with no change since the newest version records no `beforeGetBack`;
  - an ignored file where the version writes is refused;
  - Cancel changes nothing.
- **In an unborn repository holding versions:** the same cases, with `.git/index` byte-for-byte unchanged throughout.
- **A repository with commits:** today's tests pass unchanged, on the `stash` case.
- **Page:**
  - `version-actions.js`: the notices for both paths;
  - `kept-versions.js` and `words.js`: the trigger texts in both vocabularies;
  - `bridge.js`: `?getBackReply=kept`.
- **Mock-mode review** of `?mock=folder&mode=product&getBackReply=kept`: Get back of a version, its notice and Undo, and the new triggers' texts in the timeline card.

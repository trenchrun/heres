# Step 2 — Listing versions, and retention

## Goal

The page can read a repository's Heres versions, and GitCore deletes the versions the retention rule doesn't keep. The parser and the summary of a version's changes are ready for the timeline.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the `versions` read builder, `versionTimes`, and `deleteRefs`.
- `Sources/GitCore/GitRequest.swift`: the `versions` request kind.
- `Sources/GitCore/GitClient.swift`: the `versions` request's output.
- `Sources/GitCore/BridgeRequest.swift`: the `versions` bridge kind.
- `Sources/GitCore/KeptVersions.swift`: `VersionRetention`, `pruneVersions` and `deleteVersions`.
- `web/js/kept-versions.js` (new): `parseVersions` and `versionSummary`.
- `web/js/words.js`: the summary's texts for changes beyond those recorded, in both vocabularies.
- `Tests/GitCoreTests/GitCommandTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`, `Tests/GitCoreTests/KeptVersionsTests.swift`.
- `web/test/kept-versions.test.js` (new), `web/test/words.test.js`.

## Change surface

**Read request `versions`** (bridge kind `versions`, no params). Its reply is `{ "versions": <raw> }`, from:

```
for-each-ref --sort=-committerdate --format=%(refname)%00%(objectname)%00%(parent)%00%(committerdate:unix)%00%(contents)%00 refs/heres/versions/
```

- Each record ends with NUL and a newline. A message can't hold NUL, so splitting on `"\0\n"` is safe.
- Fields are NUL-separated. `%(parent)` is empty for a version without a parent.

**Action builders:**

| Builder | Command | Output relied on |
|---|---|---|
| `versionTimes` | `for-each-ref --format=%(refname)%00%(objectname)%00%(committerdate:unix) refs/heres/versions/` | one line per ref |
| `deleteRefs(_:)` | `update-ref --stdin`, stdin `delete <ref> <hash>` lines | exit 0 |

`deleteRefs` is batched within `GitRunner.inputLimit`. Each line names the hash it expects, so a ref that moved isn't deleted.

**Retention, pure:**

```swift
public enum VersionRetention {
    /// The versions to delete: all but every one from the last 24 hours, the newest of each hour for 7 days, the newest of each day for 90 days.
    public static func expired(_ versions: [(hash: CommitHash, time: Date)], now: Date, calendar: Calendar) -> Set<CommitHash>
}
```

The rule applies to one folder's versions:

1. Keep every version whose time is within 24 hours before `now`.
2. Over the 7 days before `now`, keep the newest version of each calendar hour.
3. Over the 90 days before `now`, keep the newest version of each calendar day.
4. Delete the rest, versions after `now` excepted, which are kept.

Hours and days follow `calendar`, the user's own.

```swift
extension GitClient {
    /// Deletes, per folder, the versions retention doesn't keep; returns how many it deleted.
    public func pruneVersions(now: Date, calendar: Calendar) async throws(GitError) -> Int
    /// Deletes every Heres version in the repository.
    public func deleteVersions() async throws(GitError)
}
```

GitCore groups the refs by the folder id in their names, and parses `versionTimes` itself. A line it can't read fails with a message naming the ref.

**`kept-versions.js`:**

```js
/** @typedef {{ hash: string, folderId: string, folder: string, base: string|null, time: number, trigger: string, agent: string|null,
               changes: { status: string, path: string }[], more: number, leftOut: number }} Version */
/** Reads a versions reply, newest first; throws naming the ref of a record that isn't a Heres version. */
export function parseVersions({ versions }) {}
/** A version's one-line summary in the window's words, from its recorded changes, counting those beyond them. */
export function versionSummary(version, words) {}
```

- A record is a Heres version when its subject is `Version kept by Heres` and its body is one JSON line with `heres: 1`.
- `versionSummary` builds change objects from the recorded statuses and paths, and uses `changesSummary`. The changes beyond those recorded count as other files.

```js
const versions = parseVersions(await bridge.request('versions'));
```

## Verification

Write the tests first. `swift test --filter KeptVersionsTests`, `--filter GitCommandTests` and `--filter BridgeRequestTests`; `node --test web/test/kept-versions.test.js web/test/words.test.js`; then `swift test` and `node --test 'web/test/**/*.test.js'`.

- **Retention**, on a fixed calendar and clock:
  - each boundary: 24 hours, 7 days and 90 days, each just inside and just outside;
  - two versions in one hour, and in one day;
  - a version in the future;
  - an empty list.
- **Pruning,** on a temporary repository with versions made by `recordVersion` at fixed dates:
  - only the expired refs are deleted, per folder;
  - a ref that moved since listing stays;
  - more refs than one batch holds;
  - `deleteVersions` leaves no `refs/heres/versions/`, and leaves the branches alone.
- **The request:** the builder is read-only, the kind decodes, and the reply on a temporary repository holds each version.
- **`parseVersions`:**
  - fields, an absent parent, and the newest-first order;
  - a foreign record under the prefix is rejected, naming its ref;
  - malformed JSON is rejected;
  - an empty reply gives no versions.
- **`versionSummary`:** one file, documents, images, other files, and changes beyond those recorded, in both vocabularies. `words.test.js` checks that the new entries exist in both vocabularies and that the plain ones hold no git term.

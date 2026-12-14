# Step 4 — The switch: `versions.json` and the Heres' versions tool

## Goal

A repository's choice to keep versions has a file, and the Heres' versions tool joins the catalog, on in Product mode and off in Engineering mode, with its row in Settings. Nothing records or shows yet.

## Files affected

- `Sources/GitCore/KeptFolders.swift` (new): reading and writing `versions.json`.
- `Sources/GitCore/Modes.swift`: `keptVersions` in the Working state region, after `unsaved`, on in Product mode only.
- `web/js/modes-model.js`: the tool's name and description.
- `web/js/tools.js`: the tool's id, with no controls yet.
- `Tests/GitCoreTests/KeptFoldersTests.swift` (new), `Tests/GitCoreTests/ModesTests.swift`.
- `web/test/modes-model.test.js`, `web/test/tools.test.js`.
- `web/test/fixtures/modes.json`: re-recorded.
- `docs/settings.md`: the tool and the file.

## Change surface

**Persisted data, `versions.json`** in Heres' Application Support folder, beside `modes.json`:

```json
{ "version": 1, "repositories": ["/Users/me/Website"] }
```

- `repositories` holds the common dirs' RepoKey paths of the git repositories that keep versions. A folder without git keeps versions while its history exists (step 3), and isn't listed.
- **Missing file:** no repository keeps versions.
- **Reading:** unknown keys are kept and ignored. A value of the wrong type is an error naming `<key> in <path>`, as `modes.json` names it. A higher `version` than 1 is an error naming it.
- **Writing:** turning a repository on adds its key, and turning it off removes it. Writes are atomic. Only the app writes the file.

```swift
public struct KeptFolders: Sendable, Equatable {
    public static let version = 1
    public static func fileURL(besides stateFile: URL) -> URL
    public static func read(from url: URL) throws(GitError) -> KeptFolders
    public func keepsVersions(commonDir: String) -> Bool
    public var repositories: [String] { get }
    @discardableResult public static func set(_ keeps: Bool, commonDir: String, in url: URL) throws(GitError) -> KeptFolders
}
```

```swift
let kept = try KeptFolders.read(from: KeptFolders.fileURL(besides: SelectionSnapshot.fileURL))
```

**The tool.**

| Id | Region | Engineering | Product | Name | Description |
|---|---|---|---|---|---|
| `keptVersions` | Working state | off | on | Heres' versions | "Shows the versions Heres keeps of a folder in the timeline, and offers to keep them. Versions are kept per folder, in its .git or, for a folder without git, in Heres' own folder. Takes effect with the timeline." |

- `modes.json` gains nothing new: the tool's stored value follows the existing rules.
- The window's `mode` reply lists it in `on` when it's on, through the existing code.

## Verification

Write the tests first. `swift test --filter KeptFoldersTests` and `--filter ModesTests`; `swift run make-fixtures`; `node --test web/test/modes-model.test.js web/test/tools.test.js`; then `swift test` and `node --test 'web/test/**/*.test.js'`.

- **`KeptFolders`:**
  - a missing file;
  - turning on and off;
  - a key stored as RepoKey, so a path with a symlink matches its resolved form;
  - an unknown key kept through a write;
  - wrong types and a higher version refused with their key.
- **Catalog:** ids stay unique, the order puts `keptVersions` after `unsaved`, and the defaults are on in Product only. Engineering's resolved tools are unchanged apart from the new tool, which is off.
- **Settings:** the row's name and description, in the recorded Settings reply.
- **Mock-mode review** of `settings.html?mock`: the Heres' versions row in Working state for both modes, on in Product and off in Engineering. Reset to Defaults restores them.

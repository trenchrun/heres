# Step 1: the tool catalog and the modes file in GitCore

## Goal

GitCore defines the modes, regions and tools with each mode's defaults, and reads and writes `modes.json`. It resolves a repository's mode and tools, and decodes the new requests of the Settings page and the window page. Both pages' replies are recorded as fixtures.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | New: `Mode`, `ToolRegion`, `RegionKind`, `Tool`, `ToolCatalog`, `ResolvedTools`, `ModeSettings` and its replies |
| `Sources/GitCore/SettingsRequest.swift` | The modes kinds |
| `Sources/GitCore/BridgeRequest.swift` | `mode` and `turnOnTool` |
| `Sources/make-fixtures/main.swift` | Records `web/test/fixtures/modes.json` |
| `web/test/fixtures/modes.json` | New, generated |
| `Tests/GitCoreTests/ModesTests.swift` | New |
| `Tests/GitCoreTests/SettingsRequestTests.swift` | The modes kinds |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `mode` and `turnOnTool` |
| `CLAUDE.md` | The GitCore line of Architecture: "reads and writes the agent settings file, the modes file, …" |

## Change surface

### The catalog

```swift
public enum Mode: String, CaseIterable, Sendable { case engineering, product }
public enum ToolRegion: String, CaseIterable, Sendable { case words, history, details, changes, workingState, agent, actions }
public enum RegionKind: String, Sendable { case choice, switches }
public struct Tool: Sendable, Equatable { public let id: String; public let region: ToolRegion }
```

```swift
public enum ToolCatalog {
    public static func kind(of region: ToolRegion) -> RegionKind
    /// The tools in display order, each region's together.
    public static let tools: [Tool]
    public static func defaults(_ mode: Mode) -> ResolvedTools
    /// Checks changes to a mode's tools; throws `invalidRequest` naming the first key that isn't a region or switch, or whose value doesn't fit it.
    public static func validate(_ changes: [String: JSONValue]) throws(GitError)
}
```

```swift
public struct ResolvedTools: Sendable, Equatable {
    public var choices: [ToolRegion: String]
    public var on: Set<String>
    /// Whether a switch is on or a choice tool is chosen.
    public func isActive(_ tool: String) -> Bool
}
```

- The regions, tools and defaults are the summary's catalog table, in its order. `ToolRegion.allCases` is the display order.
- `validate`:
  - A choice region's key takes a string naming one of its tools.
  - A switch's key takes `true` or `false`.
  - Any other key fails with "isn't a tool Heres knows", and a value that doesn't fit fails with the expected values.

### The file

```swift
public struct ModeSettings: Sendable, Equatable {
    public static let version = 1
    public private(set) var defaultMode: Mode?
    public static func fileURL(besides stateFile: URL) -> URL
    /// The stored settings; a missing file reads as none chosen and nothing customized.
    public static func read(from url: URL) throws(GitError) -> ModeSettings
    public func mode(ofRepository commonDir: String) -> (mode: Mode, own: Bool)
    public func resolved(_ mode: Mode) -> ResolvedTools
    public func isCustomized(_ mode: Mode) -> Bool
}
```

```swift
extension ModeSettings {
    @discardableResult public static func setDefaultMode(_ mode: Mode, in url: URL) throws(GitError) -> ModeSettings
    /// Gives the repository `mode`, or removes its own mode when `mode` is the default's.
    @discardableResult public static func setRepositoryMode(_ mode: Mode, commonDir: String, in url: URL) throws(GitError) -> ModeSettings
    @discardableResult public static func setTools(_ changes: [String: JSONValue], mode: Mode, in url: URL) throws(GitError) -> ModeSettings
    @discardableResult public static func resetTools(_ mode: Mode, in url: URL) throws(GitError) -> ModeSettings
    /// Writes a file holding only its version.
    @discardableResult public static func resetAll(_ url: URL) throws(GitError) -> ModeSettings
}
```

The file is persisted data, beside `settings.json` in Application Support:

```json
{
  "version": 1,
  "defaultMode": "product",
  "repositories": { "/Users/me/site/.git": "engineering" },
  "tools": { "product": { "notes": false }, "engineering": { "ranges": false } }
}
```

- `repositories` is keyed by `RepoKey(root: commonDir).path`, and `mode(ofRepository:)` normalizes its argument the same way. A repository without its own mode takes `defaultMode`, else Engineering.
- **`tools`:** only values that differ from the mode's defaults. `setTools` removes a key whose new value is the default, and removes the mode's entry when it ends up empty. `resetTools` removes the mode's entry.
- **Reads:**
  - A missing `version` or one other than 1 fails, as in `AgentSettings`.
  - Unknown keys at any level, and a choice naming a tool this version lacks, are kept and ignored: `resolved` uses the default for them.
  - A value of the wrong type (a mode that isn't one, a switch that isn't true or false, `repositories` or `tools` that aren't objects) fails with `invalidRequest` naming `<key> in <path>`.
- **Writes:** each write reads the file, applies its change, keeps unknown keys, and writes atomically with sorted keys, as `AgentSettings.store` does. A write also validates its own change with `ToolCatalog.validate`.

### Replies

```swift
extension ModeSettings {
    /// The window page's `mode` reply for a repository.
    public func windowReply(commonDir: String) -> [String: JSONValue]
    /// Engineering's defaults with the failure, for a file that can't be read.
    public static func windowReply(failure: String) -> [String: JSONValue]
    /// The Settings page's `modes` reply.
    public func settingsReply() -> [String: JSONValue]
}

let reply = try ModeSettings.read(from: url).windowReply(commonDir: client.repo.commonDir)
```

The window page's `mode` reply:

```json
{ "mode": "product", "own": true,
  "choices": { "words": "gitTerms", "history": "laneGraph", "details": "commitPane", "changes": "lineDiff" },
  "on": ["fetch", "notes", "pull", "reviews", "status", "uncommitted", "worktrees"], "error": null }
```

`on` is sorted. `error` holds a message only in the failure reply.

The Settings page's `modes` reply has the modes in `Mode.allCases` order, and their regions and tools in catalog order:

```json
{ "defaultMode": null,
  "modes": [ { "id": "engineering", "customized": false, "regions": [
    { "id": "history", "kind": "choice", "value": "laneGraph", "options": ["laneGraph"], "customized": false },
    { "id": "workingState", "kind": "switches", "tools": [ { "id": "uncommitted", "on": true, "customized": false } ] } ] } ] }
```

### Requests

These are interfaces between components: the kinds and params both sides agree on.

| Page | Kind | Params | Decoded as |
|---|---|---|---|
| Settings | `modes` | none | `SettingsRequest.modes` |
| Settings | `setDefaultMode` | `mode` | `.setDefaultMode(Mode)` |
| Settings | `setTools` | `mode`, `changes` (a non-empty object, validated) | `.setTools(mode: Mode, changes: [String: JSONValue])` |
| Settings | `resetTools` | `mode` | `.resetTools(Mode)` |
| Settings | `resetModes` | none | `.resetModes` |
| Window | `mode` | none | `BridgeRequest.mode` |
| Window | `turnOnTool` | `tool`, a switch's id | `BridgeRequest.turnOnTool(String)` |

- A mode that isn't `engineering` or `product` fails with `invalidRequest` naming `mode`.
- A `tool` that isn't a switch fails naming `tool`. Unexpected params fail as the existing kinds do.

### Fixtures

`swift run make-fixtures` writes `web/test/fixtures/modes.json` in the fixture format (`version` 1, `requests`):

- the `modes` request with `{}` params, answered from an empty file;
- two `mode` requests with params `{ "mode": "engineering" }` and `{ "mode": "product" }`, answering a repository in each mode with the defaults. Mock mode looks a window's reply up by its `?mode=` query, which takes the place of these params.

## Verification

- `swift test --filter ModesTests`:
  - **The catalog:** unique ids across regions and tools; every tool's region exists; Engineering's defaults have every switch on; Product's have exactly Ranges, Send Selection, Switch, New Branch and Remove and Clean Up off; both choose the one tool of each choice region.
  - **Reads:** a missing file; a file with each field; unknown keys at the top, in `tools` and in a mode, and a choice naming an unknown tool, all kept by a write and ignored by `resolved`; the wrong version; each wrong type, naming the key and the path.
  - **Writes:** each write; a default value removing its key and the emptied mode entry; `resetTools` leaving the other mode and the repositories; `resetAll`; `setRepositoryMode` with the default's mode removing the entry, and with a symlinked path reaching the same key.
  - **The repository's mode:** own, default, neither.
  - **Replies:** both window replies, the failure reply and the Settings reply, field by field.
- `swift test --filter SettingsRequestTests` and `--filter BridgeRequestTests`: each kind decoded, and each refusal naming its field.
- `swift run make-fixtures`, then `node --test 'web/test/**/*.test.js'` still passes.

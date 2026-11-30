# Step 3 — Bridge, fixtures and mock mode

## Goal

The web page can call GitCore through a typed bridge, and the same calls can be replayed in a browser from recorded fixtures. `make-fixtures` records those fixtures from a scripted repo (committed, for tests) or from a real repo (local, for reviewing the UI).

## Files affected

- `Package.swift` — adds the `make-fixtures` executable (depends on GitCore and RepoBuilder).
- `Sources/GitCore/BridgeRequest.swift` — decodes a bridge payload into a `GitRequest` or an app request, with validation.
- `Sources/RepoBuilder/ScriptedRepo.swift` — the scripted repo below.
- `Sources/make-fixtures/main.swift` — records fixtures.
- `Sources/gitview/Bridge.swift` — the `WKScriptMessageHandlerWithReply`, the events, preferences, the pasteboard.
- `Sources/gitview/AppDelegate.swift`, `WebView.swift` — bind the window's web view to a `GitClient` for the repo given as the first launch argument; without one, the page shows its "no repository" state.
- `web/js/bridge.js` — `createBridge()` (WebKit or mock), `latest()`.
- `web/js/main.js` — uses the bridge to show the repo name, proving the round trip.
- `web/test/helpers.js` — loads a fixture set and looks up a recorded response.
- `web/test/bridge.test.js` — mock bridge and `latest()` tests.
- `web/test/fixtures/scripted.json` — generated.
- `scripts/dev.sh` — serves `web/` for mock mode.
- `Tests/GitCoreTests/BridgeRequestTests.swift` — decoding tests.

## Change surface

**Bridge payloads** (both sides agree on these).
- Request: `{ kind: string, params: object }`.
- Reply: `{ ok: true, data: object }` or `{ ok: false, error: { code: string, message: string } }`.

| `kind` | `params` | `data` |
|---|---|---|
| `repoInfo` | `{}` | `RepoInfo` without `gitDir` and `commonDir` |
| `refs` | `{}` | `{ forEachRef, head }` |
| `log` | `{ scope: "all" \| "head" \| <full ref name> }` | `{ log, limit }` |
| `commit` | `{ hash }` | `{ show }` |
| `changes` | `{ hash, parent: <hash> \| "empty" }` | `{ diffTree }` |
| `fileDiff` | `{ hash, parent, path, oldPath? }` | `{ diff }` |
| `blobs` | `{ ids: [hash] }` | `{ check, small }` |
| `prefs` | `{}` | `{ global: object, repo: object }` |
| `setPrefs` | `{ global?: object, repo?: object }` | `{}`; top-level keys merge into the stored objects |
| `copyText` | `{ text }` | `{}`; puts the text on the pasteboard |

Error codes: `invalidRequest`, `noRepository`, `gitNotFound`, `notARepository`, `bareRepository`, `timeout`, `outputTooLarge`, `gitFailed`.

**Events** (Swift → JS): Swift calls `window.gitview.onEvent(event)` with `{ type: "refresh" }` or `{ type: "command", name: "focusSearch" | "toggleDiffLayout" }`. `bridge.js` defines `window.gitview`.

**Decoding.**
```swift
public enum BridgeRequest: Sendable, Equatable {
    case repoInfo, git(GitRequest), prefs, setPrefs(global: [String: JSONValue]?, repo: [String: JSONValue]?), copyText(String)
    public static func decode(kind: String, params: [String: Any]) throws(GitError) -> BridgeRequest
}
```
An unknown kind, a missing or wrong-typed param, or an invalid value throws `invalidRequest` naming the field. `setPrefs` rejects payloads over 64 KB once encoded. `JSONValue` is a small `Codable` enum for JSON values.

**Preferences.** Stored in `UserDefaults`: global under `prefs.global`, per repo under `prefs.repo.<root>`, as JSON data. Keys used by later steps: global `diffLayout` (`"unified"` | `"split"`); repo `scope` (as in `log`), `splits` (`{ log: number, top: number }`, fractions).

**bridge.js**
```js
export function createBridge(location)  // → { request(kind, params): Promise<data>, onEvent(listener) }
export function latest(fn)               // → wrapped async fn whose superseded calls never settle

const bridge = createBridge(window.location);
const info = await bridge.request('repoInfo', {});
```
- WebKit when `window.webkit?.messageHandlers?.gitview` exists. Otherwise mock, when the URL has `?mock` or `?mock=<set>`: it loads `test/fixtures/<set>.json` (default `scripted`), or `dev-fixtures/<set>.json` when the set isn't found there.
- `request` rejects with an `Error` carrying the reply's `code`. Mock lookups match `kind` plus params with keys sorted; a request that wasn't recorded rejects with `code` `notRecorded`, naming the kind and params. Mock `setPrefs` and `copyText` succeed and keep prefs in memory.

**Fixture file** (contract between `make-fixtures`, the mock bridge and the JS tests).
```json
{ "version": 1, "name": "scripted", "requests": [ { "kind": "log", "params": { "scope": "all" }, "reply": { "ok": true, "data": { "log": "…", "limit": 50000 } } } ] }
```
Requests are sorted by kind, then params. `repoInfo.root` is replaced with `/fixtures/<name>`. Re-running on the scripted repo produces an identical file.

**make-fixtures**
- No arguments: builds `ScriptedRepo` in a temporary directory and writes `web/test/fixtures/scripted.json`. It records `repoInfo`, `refs`, `log` for `all`, `head` and every ref, `commit` for every commit, `changes` for every commit against each parent (the empty tree for the root), `fileDiff` for every change, and `blobs` for the old and new blobs of every binary change.
- `--from <repo> [--commits <n>] [--name <name>]`: records `repoInfo`, `refs` and `log` (`all`), plus the per-commit requests for the newest `n` commits (default 200), into `web/dev-fixtures/<name>.json` (default: the repo's folder name). It reads the repo only through GitClient.

**ScriptedRepo.** Built on RepoBuilder. Its history, which later steps' tests rely on by subject:
1. "Initial commit": `README.md`, `src/app/main.txt`, `src/util.txt`, `assets/logo.png` (bytes), `.gitattributes` marking `*.lfs.bin` as `-text diff=lfs`.
2. "Edit main": modifies `src/app/main.txt`, including a whitespace-only line change.
3. "Rename util": `src/util.txt` → `src/helpers.txt` with one line changed.
4. Branch `feature/a` with "Add feature A" (adds `docs/a.md`) and "Copy main" (copies `src/app/main.txt` to `src/app/copy.txt`), merged into `main` with `--no-ff` ("Merge feature/a").
5. Branches `b`, `c` and `d`, one commit each, merged in one octopus merge ("Octopus merge").
6. Criss-cross: branches `x` and `y`, each merging the other's tip once ("Merge y into x", "Merge x into y").
7. "Binary and LFS": modifies `assets/logo.png`, adds `models/hull.lfs.bin` holding an LFS pointer (`size 12345`).
8. "Update LFS": changes the pointer to `size 23456`.
9. "Make script executable": mode change on `README.md`.
10. "Delete docs": deletes `docs/a.md`.
11. "Café ☕": adds `données/naïve.txt`.
12. An empty-message commit.
13. "Large file": adds `big.txt` with 4,000 lines.
14. An empty commit ("Empty commit").
Refs: `main` (HEAD), the branches above, `refs/remotes/origin/main` at step 10, symbolic `refs/remotes/origin/HEAD`, lightweight tag `v0.1` at step 3, annotated tag `v1.0` at step 10.

**dev.sh** `[port]`: serves `web/` on `127.0.0.1` (default port 8765) with `python3 -m http.server`, and prints `http://127.0.0.1:<port>/index.html?mock`.

## Verification

- `swift test --filter BridgeRequestTests`: each kind decodes from a valid payload; an unknown kind, a missing param, a wrong type, an invalid hash, a ref outside `refs/` and an oversized `setPrefs` each throw `invalidRequest` naming the field.
- `swift run make-fixtures` twice: `git diff --exit-code web/test/fixtures/` shows no change after the second run.
- `node --test web/test/bridge.test.js`: the mock bridge replays a recorded `log` reply; an unrecorded request rejects with `notRecorded`; a recorded error reply rejects with its code; `latest()` delivers only the newest of two overlapping calls.
- `scripts/build.sh debug` with no warnings. Ask, then launch once with ebbfall as the argument (`open build/gitview.app --args ~/Projects/ebbfall`): the page shows "ebbfall".

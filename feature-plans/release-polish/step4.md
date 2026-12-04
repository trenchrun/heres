# Step 4 — Fetch when a window opens

## Goal

When a repository's window opens, however it was opened, its first page runs Fetch once the history has loaded. The automatic fetch reports only what matters. A failure shows as a notice, not the error banner, and a fetch that changes nothing stays silent.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | New request `takeAutoFetch`, no params |
| `Sources/Heres/Bridge.swift` | Holds the page's fetch-on-open flag; answers `takeAutoFetch` with it and clears it |
| `Sources/Heres/WorktreePage.swift` | `init` takes `fetchOnOpen` and hands it to the bridge |
| `Sources/Heres/RepoWindowController.swift` | The page added in `init` is created with `fetchOnOpen: true`; pages added later, by switching, with `false` |
| `Sources/make-fixtures/main.swift` | `takeAutoFetch` joins the kinds the bridge answers itself and that aren't recorded |
| `web/js/sync.js` | `autoFetchNotice`: the automatic fetch's notice, or none |
| `web/js/main.js` | Takes the flag after the first load that read the refs, upstreams and remotes, and runs Fetch with the automatic notices when Fetch is enabled |
| `web/js/bridge.js` | Mock `takeAutoFetch`: `{fetch: false}`, or `{fetch: true}` once per page load with `?autoFetch` |
| `web/test/sync.test.js` | `autoFetchNotice` cases |
| `web/test/bridge.test.js` | The mock's `takeAutoFetch` with and without `?autoFetch` |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding `takeAutoFetch`; an extra param is rejected |
| `CLAUDE.md` | The rule on when actions run (see below) |
| `README.md` | "What it does" and the Fetch paragraph say that opening a repository's window fetches once, and where a failure shows |
| `skills/heres/opening.md` | "What Heres writes": opening a repository's window, from the app, `heres` or a link, fetches once. The `heres` command itself never fetches, pulls or downloads |

## Change surface

### Bridge request

`takeAutoFetch` → `{ fetch: boolean }`: true only for the first request from the page its window was created with, false afterwards and for every other page. A page that reloads asks again and gets false.

```js
const { fetch } = await bridge.request('takeAutoFetch');
```

### Swift

```swift
init(client: GitClient, selections: SelectionStore, agentStatus: AgentStatusStore, fetchOnOpen: Bool, onRefsChange: …, showWorktree: …)
```

`WorktreePage` takes it in that position and `Bridge.init` gains the same parameter. Only `RepoWindowController.init`'s `addPage` passes `true`.

### Page

- **When it runs:** the page takes the flag once, after its first load whose refs reply set the sync state (`syncStates().actions` isn't null). A first load that fails takes it after the load that succeeds, such as on Retry.
- **The run:**
  - When `fetch` is true and Fetch is enabled, the page runs the same action as the Fetch button, with the busy label "Fetching…" and the other actions disabled.
  - Without remotes, or when another action is running, it skips silently.
  - A failure of `takeAutoFetch` shows the failure notice "Fetch on open couldn't start: <message>".
- **The result,** from `sync.js`:

  ```js
  /** The automatic fetch's notice: null when nothing changed, Fetch's notice when refs changed, a failure notice for git's error. */
  export function autoFetchNotice({ before, after, error }) // → { text, failure } | null
  ```

  A failure reads "Fetching on open failed: <git's message>". It is shown with `showNotice(text, { failure: true })`, and the error banner stays hidden.

### Rule in `CLAUDE.md`

"The actions run only from a button or a menu command, never from refresh, focus, FSEvents, the CLI or `make-fixtures`." becomes:

"The actions run only from a button or a menu command, and Fetch also once when a repository's window opens, however it was opened. They never run from refresh, focus, FSEvents, switching worktrees, the CLI itself or `make-fixtures`."

## Verification

- `swift test --filter BridgeRequestTests`.
- `node --test web/test/sync.test.js web/test/bridge.test.js`:
  - `autoFetchNotice`: unchanged refs give null; a new remote branch gives Fetch's notice; an error gives the failure notice;
  - the mock: false by default, true once with `?autoFetch`.
- Mock-mode review: `?mock&autoFetch` shows "Fetching…" after the first load, then no notice. `?mock&autoFetch&actionError=fetch` shows the red notice, with the banner hidden.
- A launch, asked first, of `build/Heres.app` on a scratch clone with a local bare remote that has a new commit:
  - opening the window fetches, and the footer shows Fetch's notice;
  - switching to another worktree and pressing ⌘R don't fetch;
  - with the remote's path renamed, reopening shows the failure notice.

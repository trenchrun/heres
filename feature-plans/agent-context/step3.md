# Step 3 — The Settings page in mock mode

## Goal

The Settings page, `web/settings.html`, shows the four agent settings. Each row says what the setting does, what it costs in an agent's context and what turning it off saves, and each change is sent as it is made. GitCore defines the page's requests and the reply, and mock mode runs the page on a reply `make-fixtures` records from GitCore.

## Files affected

- `Sources/GitCore/SettingsRequest.swift` (new): `SettingsRequest` and the `settings` reply's data.
- `Tests/GitCoreTests/SettingsRequestTests.swift` (new): decoding and the reply.
- `Sources/make-fixtures/main.swift`: records `web/test/fixtures/settings.json`.
- `web/test/fixtures/settings.json` (new, generated): the default reply.
- `web/settings.html` (new): the page.
- `web/js/settings-model.js` (new): pure. It checks the reply, builds the rows and their cost text, and formats tokens.
- `web/js/settings-view.js` (new): renders the page's states.
- `web/js/settings.js` (new): the page's entry. It loads, sends changes and resets.
- `web/css/app.css`: the Settings page's rules, on the app's existing variables.
- `web/js/bridge.js`: mock replies to `settings`, `setSettings` and `resetSettings`.
- `web/test/settings-model.test.js` (new): the pure module.
- `web/test/bridge.test.js`: the mock settings kinds.
- `CLAUDE.md`: the `make-fixtures` line also covers the settings reply, and the mock mode line adds `settings.html?mock`.

## Change surface

### Requests

```swift
/// A request from the Settings page, decoded and validated from its payload.
public enum SettingsRequest: Sendable, Equatable {
    case read
    case update([String: JSONValue])
    case reset

    /// Decodes a payload's kind and params; throws `invalidRequest` naming the field at fault.
    public static func decode(kind: String, params: [String: JSONValue]) throws(GitError) -> SettingsRequest
}

let request = try SettingsRequest.decode(kind: "setSettings", params: ["links": .bool(false)])
```

| Kind | Params | Request |
|---|---|---|
| `settings` | none | `.read` |
| `setSettings` | one or more of `links`, `promptHook`, `quotedLines` (booleans) and `sizeLimit` (one of `AgentCosts.sizeLimits`) | `.update(params)` |
| `resetSettings` | none | `.reset` |

- Unknown params, an empty `setSettings`, a wrong type or a `sizeLimit` outside the list throw `invalidRequest`, naming the param.
- An unknown kind throws, naming `kind`.

### The reply

All three requests reply with the same data:

```swift
extension AgentSettings {
    /// The Settings page's reply data: the values, the costs it shows, and the latest skills failure or null.
    public func replyData(skillsFailure: String?) -> [String: JSONValue]
}
```

```json
{
  "settings": {"links": true, "promptHook": true, "sizeLimit": 25000, "quotedLines": true},
  "costs": {
    "charactersPerToken": 4, "linksDescription": 300, "linksSkill": 2000, "skillDescription": 500, "skillCore": 4000,
    "hookLimit": 9000, "sizeLimits": [25000, 12000, 6000], "maxQuotedLines": 400
  },
  "skillsFailure": null
}
```

- The values come from `AgentCosts`.
- A failure to read or write the file is `BridgeReply.failure(code: "settingsFailed", message:)`, with the message naming the file and key. Step 4's bridge sends it.

### Fixture

- `make-fixtures` without options also writes `web/test/fixtures/settings.json`. It is in the fixture format: `{"version": 1, "name": "settings", "requests": [{"kind": "settings", "params": {}, "reply": <BridgeReply.success(defaults.replyData(skillsFailure: nil)).json>}]}`.
- The usage text names the new file.

### The page

- **Location:** `web/settings.html` loads `css/app.css` and `js/settings.js`. Its title is "Settings".
- **Query:**
  - `?first` shows the introduction.
  - `?mock` runs on the mock bridge, as `index.html?mock` does.
- **`settings-model.js`:**

  ```js
  /** Checks the settings reply's data; throws naming the first field that isn't as expected. */
  export function parseSettingsReply(data) {}
  /** The page's rows for checked reply data: id, label, kind ('toggle' or 'choice'), value, options, description, cost and offText. */
  export function settingRows(reply) {}
  /** Characters as an approximate token count: characters ÷ charactersPerToken, rounded to two significant digits. */
  export function tokens(characters, charactersPerToken) {}
  ```

  - `tokens` examples: 300 → 75, 2,000 → 500, 9,000 → 2,300, 25,000 → 6,300, 6,000 → 1,500.
  - The rows, in this order:

    | Row | Kind | Says | Cost | Off, or lower |
    |---|---|---|---|---|
    | Links unprompted (`links`) | toggle | Agents cite commits, files and lines as links that open in Heres, without being asked | about `tokens(linksDescription)` in every Claude Code session, and up to `tokens(linksSkill)` each time an agent cites history | Agents link only when you ask for Heres. Applies to new sessions |
    | Prompt hook (`promptHook`) | toggle | A selection or review you send reaches your next prompt in a Claude Code session in that repository | only what you send: up to `tokens(min(hookLimit, sizeLimit))` per Send, recomputed from the current `sizeLimit` | Sends reach only an agent waiting for one, or `heres review` |
    | Size limit (`sizeLimit`) | choice of `sizeLimits`, each labelled with its characters and `tokens` | The most Heres hands an agent at once: a read of the selection or reviews, or a Send in a prompt (at most `tokens(hookLimit)` there) | the chosen limit, per read or Send | Lower: the selection keeps its first lines; reviews drop quoted lines first and never drop comments |
    | Quoted lines in reviews (`quotedLines`) | toggle | Each review comment carries the diff lines it is on, as you saw them, up to `maxQuotedLines` | grows with the lines quoted, within the size limit | Comments carry their line numbers only; agents read the files, where the lines may have moved |

  - A footer: the `heres` skill's description is in every session (about `tokens(skillDescription)`), and it loads up to `tokens(skillCore)` when you ask for Heres, plus a reference file per task.
- **The view's states:**

  | State | Shows | Behaviour |
  |---|---|---|
  | Loading | nothing until the `settings` reply | — |
  | Ready | with `?first`, an introduction: Heres works with coding agents, these settings choose what it adds to their context, and Heres ▸ Settings… opens them again. Then the rows and the footer | A change sends `setSettings` with that key alone. The reply's data replaces the shown values |
  | Skills failure | in Ready, under Links, "Heres couldn't update its skills:" and the `skillsFailure` message | Cleared by a reply without one |
  | Save failed | the row's control back at its stored value, with the error's message under that row | Cleared by the next successful reply |
  | Unreadable | the `settingsFailed` message and a Reset to Defaults button, with no rows | Reset sends `resetSettings`, and its reply enters Ready |
  | Malformed reply | `parseSettingsReply`'s error | — |

  Controls are disabled while a request is in flight.
- **The mock bridge:**
  - `settings` replays the `settings` fixture set, whatever `?mock` names.
  - `setSettings` merges into values kept in `localStorage` under `heres.mock.settings` and replies with them.
  - `resetSettings` clears them.
  - Query flags:
    - `?settingsError`: `settings` fails with `settingsFailed`, naming `sizeLimit` in `settings.json`, until a `resetSettings`.
    - `?saveError`: `setSettings` fails with `settingsFailed`.
    - `?skillsFailure`: the replies carry a skills failure message.

## Verification

- **`swift test --filter SettingsRequestTests`:**
  - The three kinds decode.
  - These throw, naming the param or `kind`:
    - `setSettings` with no params;
    - with an unknown param;
    - with `links: "no"`;
    - with `sizeLimit: 7`;
    - `settings` with a param;
    - an unknown kind.
  - `replyData` holds the values, every cost from `AgentCosts`, and `skillsFailure` as null or the message.
- **`swift run make-fixtures`** writes `settings.json`, and a second run leaves it unchanged.
- **`node --test web/test/settings-model.test.js`:**
  - `parseSettingsReply` accepts the fixture's data, and rejects these, naming the field:
    - a missing `costs`;
    - a non-boolean `links`;
    - a `sizeLimit` absent from `sizeLimits`.
  - `settingRows` gives the four rows in order, with their kinds and values.
  - The hook's cost follows `sizeLimit`: 2,300 at 25,000 and 1,500 at 6,000.
  - The size options carry their token labels, and `tokens` gives the examples above.
- **`node --test web/test/bridge.test.js`:**
  - Mock `settings` returns the fixture's data.
  - `setSettings` merges and persists for the next `settings`.
  - `resetSettings` restores the fixture's values.
  - Each flag gives its failure or skills failure.
- **The web suite:** `node --test 'web/test/**/*.test.js'`.
- **Mock mode:** `scripts/dev.sh`, then `open` each of these, in light and dark appearance:
  - `settings.html?mock`: Ready. Toggling persists across a reload, and changing the size limit updates the hook's cost.
  - `settings.html?mock&first`: the introduction above the rows.
  - `settings.html?mock&settingsError`: Unreadable. Reset leads to Ready.
  - `settings.html?mock&saveError`: a change reverts, with the error under its row.
  - `settings.html?mock&skillsFailure`: the message under Links.

## Left to later steps

The Swift bridge that answers these requests, the window and the menu item are step 4.

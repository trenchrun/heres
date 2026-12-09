# Step 5: the mode question and the Modes section in Settings

## Goal

The Settings window asks for a mode while none is chosen, before the introduction and settings it shows today. Settings gains a Modes section ahead of the agent settings: the default mode, and every tool of each mode with Reset to Defaults.

## Files affected

| File | Change |
|---|---|
| `web/js/modes-model.js` | New pure module: the `modes` reply's parsing, the question's texts, and each mode's rows |
| `web/js/modes-view.js` | New: the mode question and the Modes section |
| `web/js/settings.js` | Asks for `modes` beside `settings`; the question first with `?chooseMode`; the section's changes |
| `web/js/settings-view.js` | Leaves room for the Modes section above the agent settings' legend, and the introduction after the question |
| `web/js/bridge.js` | Mock mode's modes kinds and their failures |
| `web/css/app.css` | The question and the section |
| `web/test/modes-model.test.js` | New |
| `web/test/bridge.test.js` | The mock modes kinds |
| `docs/settings.md` | A Modes section |
| `README.md` | The Documentation line for Settings: "modes and their tools, and what Heres adds to an agent's context" |

## Change surface

### `web/js/modes-model.js`

```js
/** Checks the `modes` reply; throws naming the first field that isn't as expected. */
export function parseModesReply(data) // → { defaultMode: string|null, modes: [{ id, customized, regions }] }
/** The mode question's heading, one choice per mode with its description, and the footer. */
export const QUESTION;
/** A mode's rows: a heading per region, then a choice row or a switch row per tool, each with its name and description. */
export function modeRows(reply, modeId) // → [{ id, region, kind: 'choice'|'switch', label, description, value, options, customized }]

const rows = modeRows(parseModesReply(await bridge.request('modes')), 'product');
```

- Names come from `MODE_NAMES` and `TOOL_NAMES` in `tools.js`.
- Each region and tool has a one-line description. For a switch, it says what the tool shows, as in the summary's table of what a switch hides when off.
- `parseModesReply` rejects an unknown mode or region kind, and an id without a name.
- The question's texts:
  - **Heading:** "How will you use Heres?"
  - **Engineering:** "For software engineers: the commit graph with branch lanes, each commit's changed files and their line diffs, and actions on branches and worktrees."
  - **Product:** "For anyone who lets an AI agent work on their files: what changed in each version, in plain words, and comments that reach the agent."
  - **Footer:** "Each repository can use the other mode from View ▸ Mode, and Settings changes the default and each mode's tools."

### The mode question

| State | Shows |
|---|---|
| asking | the heading, a button per mode with its name and description, and the footer |
| saving | the same, disabled |
| failed | the same, enabled, with the bridge's message as an alert |

- Choosing a mode sends `setDefaultMode { mode }`.
- On success, the page shows today's introduction (only with `?first`) and the settings, with the Modes section showing the chosen mode's tools.

### The Modes section

| State | Shows |
|---|---|
| loading | nothing |
| ready | Default mode, a choice of mode names described as "For repositories without their own mode (View ▸ Mode)"; a "Tools for" control picking the mode to show, starting at the default's; that mode's rows; Reset <mode name> to Defaults, enabled while the mode is customized |
| busy | the same, the changed control and Reset disabled until the reply |
| unreadable | the `modesFailed` message and Reset Modes |
| failed | a reply that doesn't parse, as the agent settings' failed state |

- **Rows:** a choice row is a pop-up of its region's options, a single one in this plan, and a switch row is a switch. A customized row is marked as changed from the default.
- **Changes** send `setTools { mode, changes: { <id>: <value> } }`. Default mode sends `setDefaultMode`, Reset sends `resetTools { mode }` and Reset Modes sends `resetModes`. Each reply replaces the section's data, and a failed write shows its message on the row, as the agent settings' save errors do.
- **Separate failures.** The Modes section and the agent settings load and fail separately. A failed `modes` request leaves the agent settings working, and the other way round.
- **Page flow.** With `?chooseMode`, the page shows the question first. With `?first`, the introduction follows the question. Without `?chooseMode`, the page opens on the settings with the section.

### Mock mode

- `modes`, `setDefaultMode`, `setTools`, `resetTools` and `resetModes` answer from the fixture's `modes` reply. The writes apply in memory, resolving against the reply's defaults, so customized flags and Reset follow.
- `?modesError` answers `modes` with `modesFailed` and an unreadable file's message naming `modes.json`. `?modesSaveError` fails the writes, as `?saveError` does for the agent settings.
- `settings.html?mock&chooseMode&first` shows a new user's flow, and `settings.html?mock&chooseMode` an existing user's.

### Docs

- **`docs/settings.md`:** a Modes section before the agent settings: the first-launch question, the default mode, a repository's own mode from View ▸ Mode, each mode's tools with Reset to Defaults, offers turning a tool on in the current mode, and `modes.json` with what happens when it can't be read.
- **README:** the Documentation line above.

## Verification

- `node --test web/test/modes-model.test.js`:
  - The fixture's reply parses, and each malformed field is rejected by name.
  - `modeRows` for both modes: headings, kinds, values, customized marks.
  - Every id has a name and a description.
- `node --test web/test/bridge.test.js`: each mock modes kind, the in-memory writes, Reset, and both failures.
- `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review:**
  - `settings.html?mock`: the Modes section above the agent settings. Switching "Tools for" between modes; turning a switch off marks it customized and enables Reset; Reset clears it.
  - `settings.html?mock&chooseMode&first`: the question, then the introduction and settings with the chosen mode.
  - `settings.html?mock&chooseMode`: the question, then the settings without the introduction.
  - `settings.html?mock&modesError`: the section's error with Reset Modes, and the agent settings still working.
  - `settings.html?mock&modesSaveError`: a failed write's message on its row.

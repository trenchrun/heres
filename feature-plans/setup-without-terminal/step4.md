# Step 4: Settings' Setup section

## Goal

Settings opens with a Setup section that has rows for Git, Claude Code and, when it applies, where Heres runs from. The rows carry step 3's controls: Install Command Line Tools…, Connect…, Reconnect…, Copy Message and the terminal command. They speak the default mode's vocabulary. Step 5's assistant reuses the same model and view.

## Files affected

| File | Change |
|---|---|
| `web/js/setup-model.js` | new: parses `setup` and `claudeStatus`, builds the rows in a vocabulary |
| `web/js/setup-view.js` | new: the Setup section and its rows |
| `web/js/words.js` | a `setup` group in both vocabularies |
| `web/js/modes-model.js` | `modeWords`: a mode's Words tool from the `modes` reply |
| `web/js/settings.js` | loads the setup, sends its actions, re-reads it while the tools install |
| `web/js/settings-view.js` | places the Setup section first, after the first-launch introduction |
| `web/js/bridge.js` | the mock Settings bridge answers the setup kinds |
| `web/css/app.css` | the rows' styles |
| `web/test/setup-model.test.js` | new |
| `web/test/modes-model.test.js` | `modeWords` |
| `web/test/bridge.test.js` | the mock setup kinds |
| `docs/settings.md` | a Setup section |
| `docs/development.md` | the mock parameters |
| `docs/claude-code.md` | the plugin section offers Connect to Claude, in Settings, before the `/plugin` commands |
| `README.md` | Works with Claude Code: Connect to Claude, then the `/plugin` commands |

## Change surface

### `setup-model.js`

```js
/** Checks the `setup` reply; throws naming the first field that isn't as expected. */
export function parseSetupReply(data)
/** Checks the `claudeStatus` reply, or `connectClaude`'s `status`; throws naming the field. */
export function parseClaudeStatus(data)
/** The Setup rows for a vocabulary: location when it isn't stable, then git, then Claude Code. */
export function setupRows({ setup, claude, words, busy, errors })
```

Each row is `{ id, title, status, detail, actions, command }`:

- `id` is `location`, `git` or `claude`.
- `actions` is `[{ id, label, enabled }]`, with ids `installGitTools`, `connect`, `reconnect`, `copyMessage` and `retry`.
- `command` is `{ text, label }` for a command with its Copy button, or null.
- `busy` holds the ids of actions in flight.
- `errors` maps a row id to the message of its last failed action.

Example call site in `settings.js`:

```js
section.show({ kind: 'ready', rows: setupRows({ setup, claude, words: vocabulary, busy, errors }) });
```

### The rows' states (view)

| Row | State | Shows |
|---|---|---|
| Location | `translocated` or `readOnly` | quit Heres, drag it to Applications and open it from there |
| Git | found | git terms: "Installed" and the path. Plain words: "Ready" |
| Git | missing | what's needed and what Apple's dialog asks, and Install Command Line Tools… (git terms) or Install… (plain words). Git terms add Homebrew's git as the other way |
| Git | installing | "Waiting for Apple's installer", what to do in its dialog, and Open Installer Again |
| Claude Code | `notFound` | Claude Code wasn't found where Heres looks, and Copy Message with what it does. Git terms add the `terminal` command with Copy |
| Claude Code | `notConnected` | what connecting brings, and Connect…. Git terms add the `terminal` command |
| Claude Code | `disabled` | the plugin is installed but off, and Connect… |
| Claude Code | `connected` | "Connected", with the version in git terms, and Reconnect… |
| Claude Code | `failed` | Claude Code's message, and Try Again |
| Claude Code | any, location not `stable` | Connect… and Reconnect… disabled, pointing to the Location row |

- An action in flight disables its button and shows "Installing…", "Connecting…" or "Copied".
- A failed action shows its message under its row.

`modeWords(reply, modeId)` returns `'gitTerms'` or `'plainWords'`, the value of the mode's `words` region. Settings uses the default mode's vocabulary, or git terms while no default is chosen.

### `settings.js`

- **Loading.** It asks for `setup` and `claudeStatus` beside `settings` and `modes`, and shows the rows once the modes reply gives the vocabulary.
  - A `setup` reply that doesn't parse puts the section in a failed state with the message.
  - A failed `claudeStatus` request becomes a `failed` Claude row.
- **While git is `installing`,** it asks for `setup` again every 3 seconds and stops once the state changes.
- **Actions:**

  | Action | Request | Then |
  |---|---|---|
  | `installGitTools` | `installGitTools` | asks for `setup` again |
  | `connect`, `reconnect` | `connectClaude` | shows the reply's `status`; `cancelled` changes nothing |
  | `copyMessage`, a command's Copy | `copyText` | shows "Copied" for 2 seconds |
  | `retry` | `claudeStatus` | shows the new status |

### The mock bridge

`settings.html?mock` answers the setup kinds:

| Parameter | Effect |
|---|---|
| `?git=missing\|installing` | git's state; found without it |
| `?location=translocated\|readOnly` | the location; `stable` without it |
| `?claude=notFound\|notConnected\|disabled\|connected\|failed` | the status; `notConnected` without it |
| `?connectReply=connected\|cancelled\|differentCommand\|failed` | `connectClaude`'s answer after 1 second: `connected` by default; `differentCommand` and `failed` fail as `claudeFailed` with step 3's message or a sample |
| `?gitToolsError` | `installGitTools` fails as `gitToolsFailed` |
| `?defaultMode=engineering\|product` | the modes reply's default mode, for the vocabulary |

- Without `?gitToolsError`, `installGitTools` turns git to `installing`, and the third `setup` after it answers `found`.
- `copyText` stores the text in `globalThis.heres.lastCopied`, as the window's mock does.

### Docs

- `docs/settings.md` gains a Setup section before Modes. It covers each row and what Connect to Claude changes. It says the plugin links to the copy of Heres that connected it, and that the Code tab is untested unless Open's first test passed.
- `docs/development.md` lists the parameters above.
- `docs/claude-code.md` and the README's Works with Claude Code lead with Connect to Claude: where it is, what its sheet changes, and the message to paste without a `claude` command. The `/plugin` commands follow as the terminal route.

## Verification

- **`node --test web/test/setup-model.test.js`:**
  - The parsers accept each state and name a wrong field.
  - The rows for each git, location and Claude state in both vocabularies: titles, actions, enabled flags, and the command only in git terms.
  - A busy action, and an error under its row.
- **`node --test web/test/modes-model.test.js`:** `modeWords` for both modes and for a customized Words choice.
- **`node --test web/test/bridge.test.js`:** each parameter's reply, the installing sequence, and `copyText`.
- **`node --test 'web/test/**/*.test.js'`** passes, the vocabularies' same-keys test included.
- **Mock-mode review of `settings.html?mock`:**
  - the default;
  - `&git=missing`, `&git=installing`, and Install from `&git=missing` until git is found;
  - `&location=translocated`;
  - each `&claude=`, and each `&connectReply=`;
  - `&defaultMode=product` for plain words;
  - Copy Message.
- **Asked first, one launch of the debug build** against a scratch `CLAUDE_CONFIG_DIR`, with `open --env CLAUDE_CONFIG_DIR=<scratch> build/Heres.app`:
  1. With a fresh scratch config, Connect… shows the sheet. Its Connect fails naming `heres plugin path`: GitHub's marketplace on `main` still holds the copy-mode command until `modes` merges.
  2. With the checkout's marketplace added to the scratch config first (`claude plugin marketplace add <checkout>`), Connect… shows a sheet without the marketplace line, and connects. The row shows Connected with the version, and the scratch cache's links point into `build/Heres.app`.
  3. Reconnect… shows the update sheet and stays Connected.
- **The message to paste,** from this implementing session's Bash, with a fresh scratch `CLAUDE_CONFIG_DIR`: running the copied message's command installs the plugin. If Claude Code refuses it inside a session, stop and ask before going on.
- **Open's first test,** only if the Claude desktop app is installed and the user agrees, asked first:
  1. Connect the user's own Claude config from a build installed with `scripts/install.sh`.
  2. Check that a Code tab session lists Heres' skill and tools, and that a Send from Heres reaches its next prompt.
  3. Record the result in `docs/modes-roadmap.md`'s Open, and say in `docs/settings.md` whether the Code tab is supported.

  Without the desktop app, the test stays in Open.

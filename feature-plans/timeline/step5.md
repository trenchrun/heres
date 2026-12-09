# Step 5: the `website` fixture set and `user.email`

## Goal

The refs request also reads the repository's `user.email`, which the timeline needs to say "You". A second scripted repo, shaped like the reference user's website project, is recorded as the `website` fixture set. `?mock=website` shows it, so the timeline's steps can be reviewed on a Product-like history.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | The `userEmail` read |
| `Sources/GitCore/GitClient.swift` | The `refs` reply's `userEmail` output |
| `Tests/GitCoreTests/GitCommandTests.swift` | Its arguments; among the read-only builders |
| `Tests/GitCoreTests/GitClientTests.swift` | The `refs` reply with `user.email` set and unset |
| `Sources/RepoBuilder/WebsiteRepo.swift` | New: the scripted website repo |
| `Sources/RepoBuilder/RepoBuilder.swift` | `merge` and `squashMerge` take an optional author, as `commit` does |
| `Sources/make-fixtures/main.swift` | Records the `website` set |
| `web/test/fixtures/website.json` | New, recorded |
| `web/test/fixtures/scripted.json` | Re-recorded: `refs` gains `userEmail` |
| `web/js/bridge.js` | `?sessions` in the `website` set's folders |
| `web/test/bridge.test.js` | The `website` set's sessions |
| `web/js/parse.js` | `parseUserEmail` |
| `web/test/parse.test.js` | `parseUserEmail` on both fixtures and malformed input |
| `docs/development.md` | The `website` set |
| `CLAUDE.md` | Architecture: `make-fixtures` builds the scripted repos |

## Change surface

### The read (a command the code runs)

```text
git config -z --get user.email
```

- It prints the value followed by NUL, or exits 1 with no output when it's unset. Both are accepted.
- It reads every config file git reads for the repository. Tests set it in the repository's own config only.
- `GitCommand.userEmail` is a read: `config` is already a read-only subcommand.

### `refs` reply

The reply gains the output `userEmail`, the command's raw stdout, beside `agentPatterns`.

### `web/js/parse.js`

```js
/** Reads the refs reply's user.email: the value, or null when it's unset; throws for output that doesn't end in NUL. */
export function parseUserEmail({ userEmail });
```

### `WebsiteRepo` (its subjects are its contract, as `ScriptedRepo`'s are)

`user.email` is `you@example.com`. The identities:

| Who | Author | Trailer |
|---|---|---|
| You | `Sam Rivera <you@example.com>` | none |
| Claude | You | `Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>` |
| Ana, a teammate | `Ana Lima <ana@example.com>` | none |
| Codex | `Codex <noreply@openai.com>` | none |

The history, oldest first:

| # | On | Subject | By |
|---|---|---|---|
| 1 | `main` | Start the pet insurance site | You |
| 2 | `main` | Add the plans page | Claude |
| 3 | `main` | Fix the footer links | Ana |
| 4–6 | `new-footer`, from 3 | Redesign the footer · Add social links to the footer · Make the footer smaller on phones | Claude, Claude, You |
| 7 | `main` | Update the cat prices | You |
| 8 | `main` | Merge pull request #3 from sam/new-footer (merge of 6; `new-footer` deleted) | You |
| 9 | `faq-page`, from 8 | Add the FAQ page | Claude |
| 10 | `main` | Merge branch 'faq-page' (merge of 9; `faq-page` deleted); tag `launch` | You |
| 11 | `main` | Add a contact form (a squash merge; its branch deleted) | Claude |
| 12–13 | `spring-sale`, from 11 | Add the spring sale banner · Shorten the sale text; `sale-banner` points at 12 | You, Ana |
| 14 | `main` | Change the hero text | You |
| 15 | detached worktree `quiet-river`, from 14 | Try a darker theme | Codex |
| 16 | `main` | Reword the dog plans | Claude |
| 17–18 | `worktree-new-pricing-page` in worktree `new-pricing-page`, from 16 | Add the new pricing page · Compare plans in a table | Claude |
| 19–20 | `origin/main` only, from 16 | Fix a typo on the plans page · Add the dog breed list | Ana |

- `worktree-bright-running-fox`, in worktree `bright-running-fox`, sits at 16 with no commits and a new, uncommitted `gallery.html`.
- `new-pricing-page` has an uncommitted edit to `pricing.html`.
- The main folder has an uncommitted edit to `plans.html` and a new `notes.txt`.
- **`origin`** is config only and never fetched, as in `ScriptedRepo`:
  - `main` tracks `origin/main`, two behind it and none ahead;
  - `origin/HEAD` points at `origin/main`.
- Worktrees sit beside the repo, as `ScriptedRepo`'s do.

### Recording

`make-fixtures` records `website` as it records `scripted`:

- `repoInfo`, `refs`, `aheadBehind` and `tracks`;
- `worktrees` compact and full;
- `log` with the All scope and the detached HEAD;
- `commit` and `changes` for every logged commit, with their files' diffs;
- the main folder's uncommitted changes and their diffs.

Paths become `/fixtures/website` and `/fixtures/<folder>`.

### Mock sessions

`?sessions=<case>` keeps its cases and gives each set its own folders:

| Role | `scripted` | `website` |
|---|---|---|
| The shown folder | `/fixtures/scripted` | `/fixtures/website` |
| x | `/fixtures/x` | `/fixtures/new-pricing-page` |
| y | `/fixtures/y` | `/fixtures/bright-running-fox` |
| `squashed` | `/fixtures/squashed` | `/fixtures/quiet-river` |

## Verification

- `swift test --filter GitCommandTests`: the arguments, and `userEmail` among the read-only builders.
- `swift test --filter GitClientTests`: the `refs` reply's `userEmail` with `user.email` set in the repository's config, and empty when it's unset.
- `node --test web/test/parse.test.js`:
  - `parseUserEmail` gives `you@example.com` on `website`, and null on `scripted`;
  - malformed input fails naming what was expected.
- `node --test web/test/bridge.test.js`: `?mock=website&sessions=<case>` gives the `website` folders, and the scripted set's cases are unchanged.
- `swift run make-fixtures`: `website.json` is written, `scripted.json` changes only by `refs`' `userEmail`, and `modes.json` doesn't change.
- `node --test 'web/test/**/*.test.js'` passes on the re-recorded fixtures.
- **Mock-mode review** of `?mock=website`, Engineering mode:
  - the lane graph with every commit above, Claude's and Codex's agent icons, and the `launch` tag;
  - the worktree marks and changes marks;
  - the worktree switcher and its overview, with `&sessions=working`;
  - the uncommitted changes;
  - `origin/main ↓2` in the status bar.

## Left to later steps

The timeline's use of `user.email`: step 6.

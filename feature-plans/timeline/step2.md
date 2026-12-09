# Step 2: plain words, the module and the shared texts

## Goal

A pure module holds the window's two vocabularies. The texts every mode shows take the window's vocabulary: the files and diff panes, the page's own notices and error lead-ins, the offers, the context menus, the uncommitted toggle and summary, and the notes' and review's texts. With Git terms they read exactly as today. With Plain words chosen, through Settings or `?on=plainWords`, they use the summary's vocabulary.

## Files affected

| File | Change |
|---|---|
| `web/js/words.js` | New pure module: both vocabularies, the git terms, `vocabulary` and `fill` |
| `web/test/words.test.js` | New |
| `web/js/main.js` | Keeps the window's vocabulary, gives it to the modules and views below, takes its own notices and lead-ins from it, and redraws on a change |
| `web/js/diff-view.js` | Its texts from the vocabulary; `setWords` |
| `web/js/files-view.js` | Its texts from the vocabulary; `setWords` |
| `web/js/uncommitted.js` | `uncommittedSummary` and `toggleState` take the vocabulary |
| `web/js/notes.js` | The places' texts take the vocabulary |
| `web/js/review.js` | Its refusal takes the vocabulary |
| `web/js/menus.js` | Every menu's titles take the vocabulary |
| `web/js/tools.js` | `offerText`'s arrivals take the vocabulary |
| `web/test/uncommitted.test.js`, `menus.test.js`, `notes.test.js`, `review.test.js`, `tools.test.js` | Pass the git-terms vocabulary |

## Change surface

### `web/js/words.js`

```js
/** The texts that differ by the Words tool, by its id: both hold the same groups and keys, a group per module or view that shows them. */
export const WORDS; // { gitTerms: { [group]: { [key]: Text } }, plainWords: { … } }
/** @typedef {string | { one: string, other: string }} Text */ // a string with {placeholders}, or a plural pair picked by `count`

/** The words no plain text contains, matched whole and in any case. */
export const GIT_TERMS; // commit(s), branch(es), merge(d), diff(s), repository, repositories, repo, uncommitted, worktree(s), HEAD, hash,
                        // upstream, remote(s), fetch(ed), pull(ed), stash(ed), checkout, check out, untracked, staged, detached, rebase, ref(s)

/** The texts for a mode's tools: plain words while `plainWords` is chosen, else git terms. */
export function vocabulary(tools);

/** Fills a text's {placeholders} from `values`; a plural pair picks `one` or `other` by `values.count`; throws naming a placeholder without a value. */
export function fill(text, values = {});
```

```js
showNotice(fill(state.words.notices.notInHistory, { version: shortHash(target.commit) }));
```

- **The git-terms vocabulary** holds today's exact texts. The plain one follows the summary's vocabulary table.
  - Plain texts show no hashes, except where a version ID is the only way to tell versions apart, such as a merge's previous versions in the files pane.
  - Placeholder values, such as branch, file and folder names, are inserted as they are.
- **What moves:** only texts that contain a git term, in either the text or its plain counterpart. Texts like "Select a file" stay literals.
- **Calls:** a pure function that shows text takes the vocabulary as its last parameter, such as `uncommittedSummary({ head, branch, changes }, words)`. A view gets `setWords(words)`, which redraws what it shows.

### `main.js`

- `state.words` is `vocabulary(state.tools)`. `applyTools` sets it.
- **A change of Words redraws:** the panes, the toolbar's texts, the notes, review and offer bars, and the uncommitted toggle's label and title.
- A notice already showing keeps its words.
- The static texts this step's areas show in `index.html`, such as the Uncommitted toggle's label and the panes' `aria-label`s, are set from the vocabulary.

### Examples of plain texts (the rest follow the table)

| Where | Git terms (today) | Plain words |
|---|---|---|
| Uncommitted toggle | Uncommitted | Unsaved changes |
| Its tooltip | 3 uncommitted changes | 3 changes not saved as a version yet |
| Offer | A range of commits, but Ranges is off in Product mode. | Some versions to review, but Ranges is off in Product mode. |
| Commit menu | Send Commit to Agent · New Branch from Here… · Copy Hash · Copy Subject | Send Version to Agent · New Draft from Here… · Copy Version ID · Copy Summary |
| Worktree menu | Switch to Worktree · Show Uncommitted Changes | Open This Draft's Folder · Show Changes Not Saved as a Version Yet |
| Diff pane | Show diff · Large diff | Show What Changed · Large change |
| Notice | Commit a1b2c3d4 isn't in the loaded history: no branch or tag reaches it, or it's past the commit limit. | This version isn't in the history Heres loaded: no draft or tag reaches it, or it's past the version limit. |

Tool names, such as Ranges in the offer, stay as Settings names them.

## Verification

- `node --test web/test/words.test.js`:
  - both vocabularies hold the same groups and keys;
  - each entry pair has the same kind (string or plural pair) and the same placeholders;
  - no plain text contains a word of `GIT_TERMS`;
  - `fill` fills, picks `one` and `other`, and throws naming a missing placeholder;
  - `vocabulary` picks by the Words choice.
- `node --test 'web/test/**/*.test.js'`: the existing tests pass the git-terms vocabulary and keep their assertions.
- **A check for leftovers:** run `grep -nE "\b(commits?|branch(es)?|merged?|diffs?|repositor(y|ies)|uncommitted|worktrees?|HEAD|hash)\b"` on this step's modules and views. Each remaining hit is a comment, a request or kind name, or a text moved to the vocabulary.
- **Mock-mode review:**
  - `?mock` against today's page: every text unchanged.
  - `?mock&on=plainWords`: the commit, worktree, file and diff menus; the uncommitted toggle and summary (`?mock` with Uncommitted on); the diff states of the scripted fixture's files (binary, LFS, large, mode change, repository); `?mock&notes`; a review's refusal; an offer (`?mock&mode=product&notes&off=notes`); a notice for a commit outside the history (`?mock&navigate=` with an unknown hash).

## Tests changed

The existing tests of `uncommittedSummary`, `toggleState`, the menus, the notes' places, the review's refusal and `offerText` gain the git-terms vocabulary as an argument. Their assertions don't change.

## Left to later steps

- The lane graph, commit pane, labels, ranges, worktree switcher and status badge: step 3.
- The actions, and the app's menus and alerts: step 4.
- Product's default: step 7.

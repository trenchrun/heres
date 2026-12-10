# Step 8: changes summaries

## Goal

What's selected gets a one-line summary of its changes by kind of file, such as "02-harbour and 2 other documents changed, cover replaced and 3 other files changed". It shows at the top of the one scroll and in the selected timeline card, built from the changes the window has already loaded.

## Files affected

| File | Change |
|---|---|
| `web/js/changes-summary.js` | New: the summary line |
| `web/test/changes-summary.test.js` | New |
| `web/js/words.js` | The summary's phrases, in both vocabularies |
| `web/js/changes-scroll-view.js` | The line above the first section |
| `web/js/details-view.js` | `setChangesSummary` in the card layout |
| `web/js/main.js` | Gives both the line when changes load |
| `web/css/app.css` | The line in both places |
| `docs/settings.md` | The summary in What changed and Timeline card |

## Change surface

### `changes-summary.js`

```js
/** The summary line of a list of changes in the window's words: a phrase per group with changes, joined; '' for none. */
export function changesSummary(changes, words);
```

```js
scroll.setSummary(changesSummary(state.changes, state.words));
```

### The phrasing (a decision)

- **Groups,** by `fileKind`, in this order: documents (Markdown and text), images (image and SVG), and other files.
- **Names:**
  - a document's or an image's name is its file name without its last extension;
  - another file's name is its whole file name.
- **Status words:**
  - a group whose changes are all added is "added", and all deleted is "removed";
  - a lone image that's modified is "replaced";
  - anything else is "changed", renames included.

| Group | One | Two | More |
|---|---|---|---|
| Documents | "{name} {status}" | "{name} and {name} {status}" | "{name} and {n} other documents {status}" |
| Images | "{name} {status}" | "{n} images {status}" | "{n} images {status}" |
| Other files | "{name} {status}" | "{n} other files {status}", or "{n} files {status}" when they're the only group | same as two |

- **Joining:** phrases join with ", ", the last one with " and ".
- **Naming in "More":** the first document named is the first in the files pane's order.
- **Vocabularies:** both have the same entries, since the phrases hold no git term. A later change of wording stays in `words.js`.

### Where it shows (a view's states)

| Place | Shows |
|---|---|
| The one scroll | The line above the first section, while sections show |
| The selected timeline card | The line under the card's description: a version's changes, the unsaved card's, or a range's, once they load. Nothing while they load, fail or are empty |

```js
/** Shows the changes' summary line in a card, or nothing for ''; the commit pane shows none. */
setChangesSummary(text);
```

## Verification

- `node --test web/test/changes-summary.test.js`:
  - each group with one, two and more changes;
  - each status word, including "replaced" for one modified image and "changed" for a rename;
  - "files" without "other" when it's the only group;
  - the joining of one, two and three phrases;
  - an empty list;
  - the `book` set's recorded changes: Start the book gives "01-arrival and notes added, 3 images added and 2 other files added";
  - the same text in both vocabularies.
- `node --test web/test/words.test.js`: the new entries.
- **Mock-mode review** of `?mock=book&mode=product`: the line at the top of the scroll and in the selected card for each version, the unsaved card, and a range (`?on=ranges`).
- **Mock-mode review** of `?mock=website&mode=product`: the website's versions summarized as other files.
- **Mock-mode review** of `?mock=book&on=whatChanged`: the line at the top of the scroll and none in the commit pane.

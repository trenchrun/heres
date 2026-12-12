# Step 8 — Comments on newer versions

## Goal

A comment with a quote or an element shows on later versions of its file, not only on the version it was written on. In rendered prose it's found by its quote on the new side. On a page it's found on the After side. Its card says which version it came from, and Changed since when its passage is gone. The user sees what the agent's next version did with each comment.

## Files affected

| File | Change |
|---|---|
| `web/js/comment-versions.js` | New: comments' and places' versions, the "older" rule, the older comments on what's shown |
| `web/js/review.js` | `reviewParams` leaves out `head` |
| `web/js/prose-comments.js` | `placeProseComments` places older comments with `{ elsewhere: true }` |
| `web/js/site-comments.js` | `commentsOnSide` adds the older comments on After |
| `web/js/main.js` | `head` on uncommitted comments; older comments in prose and on After |
| `web/js/review-view.js` | The "From your review of …" line on an older comment's card |
| `web/js/words.js` | `review.fromVersion`, `review.fromUncommitted`, in both vocabularies |
| `web/test/comment-versions.test.js` | New |
| `web/test/review.test.js`, `web/test/prose-comments.test.js`, `web/test/site-comments.test.js` | `head` left out; older placement; older comments on After |
| `README.md` | Comments follow to later versions |

## Change surface

### `head`

- A comment written while the uncommitted changes are shown, alone or as a range to the working tree, gets `head`: the page's `state.head` at that moment. This covers the editor, Undo this, Keep this and page comments.
- `reviewParams` leaves out `head`, as it leaves out `key`, so the bridge, the state file and agents never see it.

### Versions and the rule

This is a decision, as the summary's "Newer versions" states:

```js
/** @typedef {{ commit: string } | { workingTree: true, head: string | null }} Version */

/** A comment's version: its commit, a range's head, or the working tree on top of its `head`. */
export function commentVersion(comment) // → Version
/** What's shown as a version: a commit with its first parent, a range's head, or the working tree on top of HEAD. */
export function placeVersion(shown, head) // → Version | null
/** The comments on other places that show on what's shown: with a quote or an element, of an older version. */
export function olderComments(comments, shown, { head, parentsOf })

const older = olderComments(state.review?.comments ?? [], shownPlace(), { head: state.head, parentsOf: (hash) => state.byHash.get(hash)?.parents });
```

1. **The shown version's ancestors** are found once per call. A walk from the shown version's commit (or from HEAD for the working tree) follows `parentsOf` through the loaded history. An unloaded commit ends its branch of the walk.
2. **A comment's commit** is older than a shown commit when it's a proper ancestor. It's older than the working tree when it's HEAD or an ancestor of HEAD.
3. **A working-tree comment** is older than a shown commit when its `head` is a proper ancestor. It's never older than the working tree. A comment without `head` is never older than anything.
4. **What's left out:**
   - comments whose own place is shown, by `notesOn`, which show as now;
   - comments without `quote` and `element`;
   - comments of a version that isn't older.
5. **Order:** the result keeps step order.

### Where they show

- **Rendered prose:**
  - A file shows the older comments whose `file` is its path or old path, and that have no `page`.
  - `placeProseComments` locates them with `{ elsewhere: true }`: beside the found item with its ranges, else at the top as `changedSince`.
- **The Website view:**
  - The After side shows the older comments with `page` whose `file` is After's file.
  - Their pins go in `previewPins` with their numbers, and their cards go in After's margin by `marginOrder`.
  - Before shows none.
- **Elsewhere:** line diffs and the details pane show no older comments.

### Cards

An older comment's card adds a line under its header:

- **Git words:** `words.review.fromVersion`, "From your review of {hash}", the commit's short hash. For a working-tree comment, `words.review.fromUncommitted`: "From your review of the uncommitted changes".
- **Plain words:** "From your review of “{subject}”", from the loaded history. For a working-tree comment: "From your review of your changes not saved as a version yet".

Edit and Delete stay on a draft's card. Stepping to an older comment goes to its own place, as now.

## Verification

- `node --test`:
  - **`comment-versions.test.js`,** on small histories:
    - a commit's descendant; the same commit; an ancestor shown; unrelated branches;
    - a merge reaching the comment through its second parent;
    - the working tree over HEAD and HEAD's ancestors;
    - a working-tree comment shown on the commit made on its `head`, and not on its `head` itself;
    - a comment without `head`;
    - unloaded history ending the walk;
    - comments without quote or element left out;
    - own-place comments left out.
  - **`review.test.js`:** `reviewParams` leaves out `head`.
  - **`prose-comments.test.js`:** an older comment found on the new side, and one at the top as `changedSince`.
  - **`site-comments.test.js`:** After lists older page comments, and Before doesn't.
- **Mock-mode review of `?mock=book&mode=product`:**
  - A comment on a paragraph of a chapter in an earlier commit.
  - A later commit that changes the same chapter shows it beside that paragraph, when it's unchanged, with "From your review of …".
  - A commit that rewrote the paragraph shows it at the top with Changed since.
  - The uncommitted changes show older comments on their chapters.
- **Mock-mode review of `?mock=website&mode=product`:**
  - A pin on Add the spring sale banner's heading.
  - Change the hero text shows it in After's margin with its pin, found.
  - With `&pinsMissing`, Changed since.
- **Mock-mode review of `?mock=book&mode=product&on=lineDiff`:** older comments don't show in line diffs.

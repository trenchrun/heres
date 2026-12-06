# Context menus for agent work — plan summary

## Goal

Right-clicking in the window shows Heres' own menu for what is under the pointer, led by the agent actions: send it to an agent, comment on it, send the review, copy it or its link. It replaces WebKit's text menu (Look Up, Translate, Search with Google, Share, Writing Tools, Speech, Services) everywhere except text fields. An item that does what a shortcut does shows that shortcut, so the menu teaches the keys an agent asks the user to press.

## Scope

- **Diff pane**, its header and body, except buttons, note and comment cards, and the editor:
  - What a right-click selects:
    - on a diff line among the selected lines, the selection stays;
    - on another diff line, that whole line becomes the selection, as a line target selects it;
    - elsewhere in the pane, the selection stays.
    - WebKit may first select the word under the pointer. That word's line counts as selected, so the word stays the selection, as in other Mac apps.
  - Items, acting on the window's selection as the shortcuts do:
    - Send Lines to Agent, or Send File to Agent without lines (⌘↩);
    - Comment on Lines, or Comment on File without lines (⇧⌘K);
    - Send Review to Agent (⇧⌘↩), while the review holds drafts;
    - a separator, then Copy (⌘C), with a text selection in the pane;
    - Copy Link to Lines, or Copy Link to File without lines, for a commit against its first parent or a range between two commits;
    - Copy Path.
  - No menu while no file's diff is shown: no file selected, loading, or failed.
- **Changed-file rows**, acting on the clicked file without selecting it:
  - Send File to Agent;
  - Comment on File, which selects the file as a click does and opens the editor on it;
  - Send Review to Agent (⇧⌘↩), while the review holds drafts;
  - a separator, then Copy Path, and Copy Link to File for a commit against its first parent or a range between two commits.
- **Commit rows and their labels:** the commit menu starts with Send Commit to Agent and a separator, before its Copy Hash, Copy Subject and Copy Link. A label's worktree or ref items still come first.
- **Details pane**, except buttons, cards and the editor:
  - Copy (⌘C) and a separator, with a text selection in the pane;
  - for a commit, the commit menu;
  - for the uncommitted changes, Send Uncommitted Changes to Agent;
  - for a range, Send Range to Agent, and Copy Link for a range between two commits.
  - No menu while the pane is empty, loading or failed.
- **What a Send sends:**
  - An item with a shortcut sends the window's selection, as ⌘↩ does.
  - The others send what was right-clicked, leaving the window's selection as it is:
    - a commit: the shown commit against its shown parent, else the commit against its first parent (the empty tree for a root), without a file;
    - the details pane's place: the window's report without its file and lines;
    - a file row: the window's place with that file, without lines.
  - Its note is the current note when the note is on what is sent and the window shows it, as `reportedNote` decides, else none.
  - After such a Send, the page shares its own selection again. `heres selection` and `read_selection` then keep describing what the window shows, while the Send keeps what was sent (`SelectionStore.update` keeps the latest Send).
- **Items:**
  - An item appears only where it applies.
  - An item with a shortcut runs that shortcut's action, so a refusal (lines in two hunks, a full review, an editor holding text) shows the same notice.
  - Swift reads the shortcut from the main menu's item for the same command, so the two can't differ.
- **Elsewhere**, a right-click shows no menu, except in the search field and the comment editor, which keep WebKit's menu for editing.
- The existing worktree, ref and overview menus stay as they are.
- `docs/cli.md`: the paragraph on right-click menus.

## Out of scope

- A Send to Agent button in the diff header: the menus and Edit ▸ Send Selection to Agent cover it.
- Comments on a commit without a file: a review's comments name a file.
- Links to the uncommitted changes or a range to the working tree: their lines move, which is why `heres link` and the MCP instructions give them no links.
- Menus on note and comment cards, whose buttons act on them, and on folder rows, the toolbar, the footer and the Settings window.
- ⌘[, ⌘], ⌥⌘[, ⌥⌘], ⌘D and ⌘U in context menus: the notes bar, the review bar, the layout toggle and the Uncommitted toggle already do the same. ⌘R stays in the View menu only, since the window refreshes on focus and on file changes.
- The skills, the plugin and the MCP instructions.

## Approach

1. **Bridge**, in GitCore and the app:
   - `contextMenu` takes three kinds of item: `{id, title, enabled?, shortcut?}`, `{copy: true}` and `{separator: true}`.
     - `shortcut` is `sendSelection`, `addComment` or `sendReview`. Swift gives the item the key equivalent of the main menu's item for that command.
     - `{copy: true}` is the standard Copy item (⌘C), which sends `copy:` to the web view. It copies what ⌘C copies: the code without the gutter. Choosing it replies `chosen: null`.
   - `link {commit, base?, file?, lines?: {side, start, end}}` → `{url}`: OpenTarget's URL for that place, file and lines in the page's worktree, checked as OpenTarget checks them. A request with only `commit` replies as today.
   - The mock bridge mirrors both.
2. **Page**:
   - `menus.js` builds each target's items and actions. A pure function there narrows the window's report for the Sends that act on what was right-clicked.
   - The line side and numbers a selection names (the split layout's column, else new unless every line is removed) move from `commentFromSelection` into `diff-selection.js`, so comments and links share them.
   - The views catch right-clicks and report what is under the pointer. `main.js` shows the menu and runs the chosen action through the functions the shortcuts call.
   - A document-level listener turns WebKit's menu off wherever no view handled the right-click, except in text fields.

## Dependencies

None.

## Open questions and defaults

- **WebKit's word selection on right-click.** Default: keep it. The rule is in lines, so the word's line is what the actions take, and Copy copies the word. Would change if a launch shows WebKit selecting nothing over code, in which case the clicked line is selected whole as on the gutter.
- **Debug builds lose Inspect Element on right-click outside text fields.** Default: accept it. Safari ▸ Develop still attaches to the web view, which is inspectable in debug builds. Would change if that turns out to be needed often, for example with a modifier that keeps WebKit's menu.
- **For a moment after a narrowed Send, the stored selection is what was sent,** until the page's share lands. Default: accept it, rather than change what `SelectionStore.send` keeps, which ⌘↩ relies on.
- **Uncommitted places get no Copy Link,** matching `heres link`. Would change together with `heres link` and the MCP instructions.

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command is added. `link` only builds a URL, and the menu items call the page actions the shortcuts already call.
- **Stored preferences:** none are added or changed.
- **Bridge contract:** additive. Items gain an optional `shortcut` and a `copy` kind, and `link` gains optional fields. The page and the app ship together.
- **Shared selection:** a right-click on a line outside the selection now changes the selection agents read, which is intended. A narrowed Send touches the stored selection only until the page's share lands.
- **What could break:**
  - copying, if the native Copy item doesn't reach the web view (⌘C itself is unchanged);
  - editing in text fields, if the listener's exception misses one;
  - the existing log and overview menus, if the commit menu's or `joinMenus`' changes alter their items.
  - The menu tests and a launch cover these.
- **Rollback:** revert each step's pull request. Step 2 reverts on its own. Reverting step 1 needs step 2 reverted first, since step 2 uses the Copy item and `link`'s new fields.

## Step index

| Step | Title | Depends on | Verified by |
|---|---|---|---|
| 1 | The diff's menu: `contextMenu` shortcuts and the Copy item, `link` for files, lines and ranges, the diff's right-click rule and items, docs | — | `swift test` (`BridgeRequestTests`: item kinds, shortcuts, `link` fields and refusals); `node --test` (menus, diff-selection, review, bridge mock); mock-mode review on `scripted.json`; a launch, asked first, to check the native menu, its shortcuts and Copy |
| 2 | Menus everywhere else: changed-file rows, Send Commit on commit rows and labels, the details pane, narrowed Sends, WebKit's menu off outside text fields, docs | 1 | `node --test` (menus, narrowed reports); mock-mode review on `scripted.json`, `scripted-edited.json` and a range; a launch, asked first, to check each surface and the text fields |

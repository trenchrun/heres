# Step 3 — Label menus and Switch Branch… (⌘B)

## Goal

Right-clicking a branch label in the log or the details pane offers Switch, Switch and Pull, or Check Out. Repository › Switch Branch… (⌘B) opens the switcher. The README and `docs/cli.md` describe switching.

## Files affected

- `web/js/menus.js`: `refMenu` takes the label's branch row and adds its switch items before Copy Name.
- `web/js/branches.js`: `labelRow`, the row a branch label's menu acts on.
- `web/js/main.js`: a local label's right-click reads `tracks` for that branch before the menu opens; the `switchBranch` menu action and the `switchBranch` command.
- `web/test/menus.test.js` and `web/test/branches.test.js`.
- `Sources/Heres/MainMenu.swift`: Repository › Switch Branch… (⌘B), after Pull.
- `Sources/Heres/RepoWindowController.swift`: its action, which sends the page the `switchBranch` command.
- `Sources/Heres/Bridge.swift`: the `switchBranch` event, `{type: 'command', name: 'switchBranch'}`.
- `README.md`: "Your work stays yours" names Switch, and the features name the switcher.
- `docs/cli.md`:
  - the footer paragraph names the branch button;
  - a paragraph on switching covers carried changes, Bring Changes and its kept stash, remote branches, Switch and Pull, the agent and left-behind sheets, and branches checked out in another worktree;
  - the right-click paragraph names the label items;
  - the list of one-at-a-time actions gains Switch.

## Change surface

### `branches.js`

```js
/** The row a branch label's menu acts on: the branch's own row, or for a remote branch a local branch tracks, that local row; null for tags. */
export function labelRow(ref, rows) // rows as branchRows returns them → BranchRow | null
```

### `menus.js`

```js
/** A ref label's menu: its switch items from `row`, when it has one, then the name it shows to copy. */
export function refMenu({ text }, row = null)

showMenu(joinMenus(refMenu(label, labelRow(label.ref, rows)), commitMenu(commit)), x, y);
```

- `MenuAction` gains `{ kind: 'switchBranch', target: SwitchTarget, pull: boolean }`.
- **Items, before a separator and Copy Name:**
  - **A local row with a `switch` action:** Switch to `<name>`, then the row's Switch and Pull label as `Switch to <name> and Pull ↓N`, when it has one.
  - **A remote row:** Check Out `<name>`, or disabled with the row's reason as its title.
  - **A remote label whose `labelRow` is a local row:**
    - Switch to `<local name>`, while that row has a `switch` action;
    - nothing for the current branch, or one checked out in another worktree.
  - **While busy:** the items show, disabled.
  - Labels with no row (tags, HEAD) keep Copy Name alone.
- Worktree labels keep the worktree menu, unchanged.

### The page (`main.js`)

- Right-clicking a local branch label reads `tracks` with that branch, then builds the menu. If the read fails, the row's counts are unknown, so the menu offers Switch without Switch and Pull.
- The `switchBranch` menu action runs the switch flow from step 2.
- The `switchBranch` command opens the switcher with focus in its filter. While the button is hidden, it shows its reason as a notice: the history hasn't loaded, or HEAD is unborn.

## Verification

Tests come first, following the `tdd` skill.

- **`node --test 'web/test/**/*.test.js'`:**
  - **`menus.test.js`:**
    - local label items with and without Switch and Pull;
    - a remote label: Check Out, disabled with its reason, or Switch to the local branch that tracks it;
    - the current branch's label without switch items;
    - the busy state;
    - tags unchanged;
    - each item's action;
  - **`branches.test.js`:** `labelRow` for local, remote, tracked-remote and tag refs.
- **Mock-mode review** with `scripts/dev.sh`, on `scripted.json`: the menus of the `b`, `main`, `origin/main`, `origin/remote-only` and `v0.1` labels, and of a worktree's branch label.
- **`scripts/build.sh debug`.**
- **A launch, asked first:**
  - the label menus;
  - the Repository menu's Switch Branch…;
  - ⌘B opening the switcher with the filter focused.
- **Doc review** of the README and `docs/cli.md` against the behaviour.

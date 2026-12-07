# Step 4 — New Branch

## Goal

New Branch creates a branch at HEAD's commit or at any commit. You can open it from the switcher, from Repository › New Branch… (⇧⌘N), or from a commit's menu. Its dialog checks the name as you type and switches to the new branch by default.

## Files affected

- `web/js/branches.js`: `branchNameProblem` and `newBranchStart`.
- `web/js/new-branch-view.js` (new): the dialog.
- `web/js/branches-view.js`: the popover's last row, New Branch….
- `web/js/menus.js`: the commit menu's New Branch from Here….
- `web/js/main.js`: opens the dialog and runs `switchBranch` with a `create` target, or `createBranch`; the `newBranch` command.
- `web/index.html`: `<dialog id="new-branch">`.
- `web/css/app.css`: the dialog.
- `web/test/branches.test.js` and `web/test/menus.test.js`.
- `Sources/Heres/MainMenu.swift`: Repository › New Branch… (⇧⌘N), after Switch Branch….
- `Sources/Heres/RepoWindowController.swift`: its action, which sends the page the `newBranch` command.
- `Sources/Heres/Bridge.swift`: the `newBranch` event, `{type: 'command', name: 'newBranch'}`.
- `README.md` and `docs/cli.md`: New Branch, and its place in the right-click paragraph and the actions that write.

## Change surface

### `branches.js`

```js
/** Why a new branch can't take this name, or null: empty, against git's branch-name rules, or taken. */
export function branchNameProblem(name, refs) // → string | null
/** How the dialog names its start: the branch at HEAD, else the commit's short hash and subject. */
export function newBranchStart({ hash, subject, head }) // → { hash, text }

const problem = branchNameProblem(input.value, state.refs.refs);
```

The rules are the decision, checked in this order. Git still checks the name when it creates the branch.

1. Empty: no message; Create stays disabled.
2. Starts with `-`, or is exactly `@` or `HEAD`.
3. Contains a space, a control character, or any of `~ ^ : ? * [ \`.
4. Contains `..`, `@{` or `//`.
5. Starts or ends with `/`, or ends with `.`.
6. A `/`-separated part starts with `.` or ends with `.lock`.
7. A local branch already has the name.
8. It clashes with a folder of branches: an existing branch is a `/`-prefix of the name, as `feat` is of `feat/x`, or the name is a `/`-prefix of an existing branch.

Each rule has its own message, such as "A branch named `feat` already exists." or "Branch names can't contain spaces.".

### Commit menu (`menus.js`)

`MenuAction` gains `{ kind: 'newBranch', start: string }`. `commitMenu` lists New Branch from Here… after Send Commit to Agent and its separator, then a separator before the Copy items.

### The dialog (`new-branch-view.js`)

- **Inputs:** the start (`newBranchStart`), the refs for `branchNameProblem`, the busy reason, and an `onCreate({ name, switchTo })` handler that resolves to null on success, or to git's message.
- **Contents:**
  - a name field, focused when the dialog opens;
  - "From `<start text>`";
  - a Switch to It checkbox, on;
  - Create and Cancel.
- **States:**
  - **empty:** Create disabled;
  - **invalid or taken:** Create disabled, with the problem shown under the field;
  - **busy:** Create disabled, with the busy reason;
  - **creating:** the inputs disabled, and Create reads "Creating…";
  - **failed:** git's message under the field, with the inputs enabled again;
  - **cancelled at a sheet:** back to the editable state.
- Esc and Cancel close the dialog. A success closes it.

### The page (`main.js`)

- **Where the dialog opens:**
  - the popover's New Branch… and the `newBranch` command open it at HEAD's commit;
  - the commit menu's item opens it at that commit.
  - While HEAD is unborn or the history hasn't loaded, the command shows that reason as a notice.
- **With Switch to It on,** the page requests `switchBranch` with `{create: name, start}` through step 2's flow and gate. Its notice is `switchNotice`'s "Created … and switched to it.".
- **With it off,** the page requests `createBranch` through the same gate. Its notice is "Created `<name>` at `<short hash>`.".

## Verification

Tests come first, following the `tdd` skill.

- **`node --test 'web/test/**/*.test.js'`:**
  - **`branches.test.js`:**
    - each name rule, with an accepted and a refused example;
    - the folder clash in both directions, against the recorded refs (`feature/a`);
    - `newBranchStart` on a branch and detached;
  - **`menus.test.js`:** the commit menu's new item, its position and its action.
- **Mock-mode review** with `scripts/dev.sh`, on `scripted.json`:
  - the dialog from the popover and from a commit's menu;
  - each state, with `?actionError=createBranch` for the failure;
  - the notice with Switch to It on and off.
- **`scripts/build.sh debug`.**
- **A launch, asked first:**
  - ⇧⌘N;
  - a branch created at HEAD and switched to;
  - a branch created at an older commit without switching;
  - a branch at an older commit while local changes block the switch, which shows the Bring Changes sheet.
- **Doc review** of the README and `docs/cli.md`.

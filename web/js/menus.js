/** The context menus' items and the action each item stands for: a worktree's, a commit's and a ref's, and their combinations. */

/** @typedef {{ id: string, title: string, enabled?: boolean } | { separator: true }} MenuItem */
/** @typedef {{ kind: 'switch'|'work'|'uncommitted'|'reveal', path: string } | { kind: 'copy', text: string } | { kind: 'link', commit: string }
    | { kind: 'remove', path: string, head: string|null, agentSession: boolean }} MenuAction */
/** @typedef {{ items: MenuItem[], actions: Map<string, MenuAction> }} Menu */

/** A worktree's menu; `hints` only from an overview row, `count` its uncommitted paths or null, `baseName` null without a base or undefined when unknown. */
export function worktreeMenu({ path, branch, prunable, head = null }, { root, baseName, count = null, hints = [], agentSession = false, busy = null }) {
  const menu = builder();
  if (!prunable) {
    menu.add('switch', 'Switch to Worktree', { kind: 'switch', path }, path !== root);
    menu.add('work', typeof baseName === 'string' ? `Review Work Since ${baseName}` : 'Review Work', { kind: 'work', path }, baseName !== null);
    menu.add('uncommitted', 'Show Uncommitted Changes', { kind: 'uncommitted', path }, count !== 0);
    menu.separator();
  }
  menu.add('copy-path', 'Copy Path', { kind: 'copy', text: path });
  if (!prunable) {
    if (branch !== null) menu.add('copy-branch', 'Copy Branch Name', { kind: 'copy', text: branch.replace(/^refs\/heads\//, '') });
    menu.add('reveal', 'Reveal in Finder', { kind: 'reveal', path });
  }
  if (hints.length > 0) menu.separator();
  for (const { kind, command } of hints) {
    if (kind === 'unlock') menu.add('copy-unlock', 'Copy Unlock Command', { kind: 'copy', text: command });
    else menu.add('remove', 'Remove Worktree…', { kind: 'remove', path, head, agentSession }, path !== root && busy === null);
  }
  return menu.result;
}

/** A commit row's menu: its full hash, its subject and its `heres://open` link to copy. */
export function commitMenu({ hash, subject }) {
  const menu = builder();
  menu.add('copy-hash', 'Copy Hash', { kind: 'copy', text: hash });
  menu.add('copy-subject', 'Copy Subject', { kind: 'copy', text: subject }, subject !== '');
  menu.add('copy-link', 'Copy Link', { kind: 'link', commit: hash });
  return menu.result;
}

/** A ref label's menu: the name it shows, such as `origin/main`, to copy. */
export function refMenu({ text }) {
  const menu = builder();
  menu.add('copy-name', 'Copy Name', { kind: 'copy', text });
  return menu.result;
}

/** Joins menus in order with a separator between them; an id an earlier menu uses gets a numbered one. */
export function joinMenus(...menus) {
  const joined = builder();
  menus.forEach((menu, index) => {
    if (index > 0) joined.separator();
    for (const item of menu.items) {
      if (item.separator) {
        joined.separator();
        continue;
      }
      let id = item.id;
      for (let number = 2; joined.result.actions.has(id); number++) id = `${item.id}-${number}`;
      joined.add(id, item.title, menu.actions.get(item.id), item.enabled);
    }
  });
  return joined.result;
}

function builder() {
  const result = { items: [], actions: new Map() };
  return {
    result,
    add(id, title, action, enabled = true) {
      result.items.push({ id, title, enabled });
      result.actions.set(id, action);
    },
    separator() {
      result.items.push({ separator: true });
    },
  };
}

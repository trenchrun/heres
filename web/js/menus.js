/** The context menus' items and the action each item stands for, by what was right-clicked, and the report a Send of it carries. */

import { lineRange } from './diff-selection.js';
import { fill } from './words.js';

/** @typedef {import('./branches.js').SwitchTarget} SwitchTarget */
/** @typedef {{ id: string, title: string, enabled?: boolean, shortcut?: 'sendSelection'|'addComment'|'sendReview' } | { copy: true }
    | { separator: true }} MenuItem */
/** @typedef {{ kind: 'switch'|'work'|'uncommitted'|'reveal', path: string } | { kind: 'copy', text: string }
    | { kind: 'link', commit: string, base?: string, file?: string, lines?: { side: 'old'|'new', start: number, end: number } }
    | { kind: 'remove', path: string, head: string|null, agentSession: boolean } | { kind: 'sendSelection'|'addComment'|'sendReview' }
    | { kind: 'send', scope: SendScope } | { kind: 'commentFile', path: string }
    | { kind: 'switchBranch', target: SwitchTarget, pull: boolean, upstream?: string } | { kind: 'newBranch', start: string }
    | { kind: 'getBack', commit: string, file?: string } | { kind: 'saveCopy', commit: string, file?: string, name?: string }
    | { kind: 'keepVersions' }} MenuAction */
/** @typedef {{ commit: { hash: string, parents: string[] } } | { place: true } | { file: { path: string, oldPath: string | null } }} SendScope */
/** @typedef {{ items: MenuItem[], actions: Map<string, MenuAction|null> }} Menu */

/** A worktree's menu; `hints` only from an overview row, `count` its uncommitted paths or null, `baseName` null without a base or undefined when unknown. */
export function worktreeMenu({ path, branch, prunable, head = null }, { root, baseName, count = null, hints = [], agentSession = false, busy = null }, words) {
  const menu = builder();
  if (!prunable) {
    menu.add('switch', words.menus.switchWorktree, { kind: 'switch', path }, path !== root);
    menu.add('work', typeof baseName === 'string' ? `Review Work Since ${baseName}` : 'Review Work', { kind: 'work', path }, baseName !== null);
    menu.add('uncommitted', words.menus.showUncommitted, { kind: 'uncommitted', path }, count !== 0);
    menu.separator();
  }
  menu.add('copy-path', 'Copy Path', { kind: 'copy', text: path });
  if (!prunable) {
    if (branch !== null) menu.add('copy-branch', words.menus.copyBranch, { kind: 'copy', text: branch.replace(/^refs\/heads\//, '') });
    menu.add('reveal', 'Reveal in Finder', { kind: 'reveal', path });
  }
  if (hints.length > 0) menu.separator();
  for (const { kind, command } of hints) {
    if (kind === 'unlock') menu.add('copy-unlock', 'Copy Unlock Command', { kind: 'copy', text: command });
    else menu.add('remove', words.menus.removeWorktree, { kind: 'remove', path, head, agentSession }, path !== root && busy === null);
  }
  return menu.result;
}

/** A commit's menu: Send to Agent, New Branch, Get back and Save a copy, disabled while `busy`, then its hash, subject and `heres://open` link to copy. */
export function commitMenu({ hash, subject, parents }, words, { busy = null } = {}) {
  const menu = builder();
  menu.add('send-commit', words.menus.sendCommit, { kind: 'send', scope: { commit: { hash, parents } } });
  menu.separator();
  menu.add('new-branch', words.menus.newBranch, { kind: 'newBranch', start: hash });
  menu.add('get-back', words.menus.getBack, { kind: 'getBack', commit: hash }, busy === null);
  menu.add('save-copy', words.menus.saveCopy, { kind: 'saveCopy', commit: hash }, busy === null);
  menu.separator();
  menu.add('copy-hash', words.menus.copyHash, { kind: 'copy', text: hash });
  menu.add('copy-subject', words.menus.copySubject, { kind: 'copy', text: subject }, subject !== '');
  menu.add('copy-link', 'Copy Link', { kind: 'link', commit: hash });
  return menu.result;
}

/** The shown folder's unsaved card's menu: Keep Versions of This Folder… while the repository doesn't `keeps` them, else nothing. */
export function unsavedMenu({ keeps }, words) {
  const menu = builder();
  if (!keeps) menu.add('keep-versions', words.keptVersions.keep, { kind: 'keepVersions' });
  return menu.result;
}

/** A ref label's menu: the switch items of its `row`, as branchRows gives it with no action running, disabled while `busy`, then the name to copy. */
export function refMenu({ ref, text }, { row = null, busy = null }, words) {
  const menu = builder();
  const enabled = busy === null;
  if (row?.kind === 'remote') {
    if (row.action === null) menu.add('check-out', row.reason, null, false);
    else menu.add('check-out', fill(words.menus.checkOut, { name: row.name }), { ...row.action, kind: 'switchBranch' }, enabled);
  } else if (row?.action?.kind === 'switch') {
    menu.add('switch-branch', `Switch to ${row.name}`, { ...row.action, kind: 'switchBranch' }, enabled);
    // a remote label acts on the local branch tracking it, whose counts its menu doesn't read
    if (row.pull !== null && row.ref === ref) {
      const title = fill(words.menus.switchAndPull, { name: row.name, behind: row.behind > 0 ? ` ↓${row.behind}` : '' });
      menu.add('switch-pull', title, { ...row.pull.action, kind: 'switchBranch' }, enabled);
    }
  }
  if (menu.result.items.length > 0) menu.separator();
  menu.add('copy-name', 'Copy Name', { kind: 'copy', text });
  return menu.result;
}

/** The diff pane's menu, acting on the window's selection: `lines` are the selected diff lines, `column` the split layout's column or null. */
export function diffMenu({ place, file, lines, column, hasText, drafts }) {
  const menu = builder();
  const what = lines.length > 0 ? 'Lines' : 'File';
  menu.add('send', `Send ${what} to Agent`, { kind: 'sendSelection' }, true, 'sendSelection');
  menu.add('comment', `Comment on ${what}`, { kind: 'addComment' }, true, 'addComment');
  if (drafts > 0) menu.add('send-review', 'Send Review to Agent', { kind: 'sendReview' }, true, 'sendReview');
  menu.separator();
  if (hasText) menu.copy();
  const linked = linkedPlace(place);
  if (linked !== null) {
    const range = lines.length > 0 ? lineRange(lines, column) : null;
    menu.add('copy-link', `Copy Link to ${what}`, { kind: 'link', ...linked, file: file.path, ...(range !== null && { lines: range }) });
  }
  menu.add('copy-path', 'Copy Path', { kind: 'copy', text: file.path });
  return menu.result;
}

/** A file's ⋯ menu: Get This File Back and Save a Copy of This File…, as `fileActions` offers them. */
export function fileActionsMenu(actions, words) {
  const menu = builder();
  addFileActions(menu, actions, words);
  return menu.result;
}

/** A changed file's menu, acting on that file in the shown place without selecting it, with the file's `actions` from `fileActions` when given. */
export function fileMenu({ path, oldPath }, { place, drafts, actions = null, words = null }) {
  const menu = builder();
  menu.add('send-file', 'Send File to Agent', { kind: 'send', scope: { file: { path, oldPath } } });
  menu.add('comment-file', 'Comment on File', { kind: 'commentFile', path });
  if (actions !== null) addFileActions(menu, actions, words);
  if (drafts > 0) menu.add('send-review', 'Send Review to Agent', { kind: 'sendReview' }, true, 'sendReview');
  menu.separator();
  menu.add('copy-path', 'Copy Path', { kind: 'copy', text: path });
  const linked = linkedPlace(place);
  if (linked !== null) menu.add('copy-link', 'Copy Link to File', { kind: 'link', ...linked, file: path });
  return menu.result;
}

/** The details pane's menu: Copy with a text selection, then the commit's menu with the gate's `busy`, or a Send of the uncommitted changes or the range. */
export function detailsMenu({ place, commit, hasText, busy = null }, words) {
  const shown = place?.kind === 'uncommitted' || place?.kind === 'range' ? placeMenu(place, words) : commitMenu(commit, words, { busy });
  if (!hasText) return shown;
  const copy = builder();
  copy.copy();
  return joinMenus(copy.result, shown);
}

/** The report a Send of what was right-clicked carries: the window's `report` narrowed to `scope`, with no note. */
export function narrowReport(report, scope) {
  const narrowed = { ...report, file: null, lines: [], truncated: false, note: null };
  if (scope.file !== undefined) return { ...narrowed, file: scope.file };
  if (scope.commit === undefined) return narrowed;
  const { hash, parents } = scope.commit;
  if (report.commit === hash && !report.uncommitted && !report.range) return narrowed;
  return { ...narrowed, commit: hash, parent: parents[0] ?? 'empty', uncommitted: false, range: false };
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
      if (item.copy) {
        joined.copy();
        continue;
      }
      let id = item.id;
      for (let number = 2; joined.result.actions.has(id); number++) id = `${item.id}-${number}`;
      joined.add(id, item.title, menu.actions.get(item.id), item.enabled, item.shortcut);
    }
  });
  return joined.result;
}

function addFileActions(menu, { getBack, saveCopy }, words) {
  if (getBack !== null) menu.add('get-back-file', words.menus.getBackFile, { kind: 'getBack', commit: getBack.source, file: getBack.path }, getBack.enabled);
  if (saveCopy !== null) {
    const action = { kind: 'saveCopy', commit: saveCopy.source, file: saveCopy.path, name: saveCopy.name };
    menu.add('save-copy-file', words.menus.saveCopyFile, action, saveCopy.enabled);
  }
}

function placeMenu(place, words) {
  const menu = builder();
  menu.add('send-place', place.kind === 'range' ? 'Send Range to Agent' : words.menus.sendUncommitted, { kind: 'send', scope: { place: true } });
  const linked = linkedPlace(place);
  if (linked !== null) {
    menu.separator();
    menu.add('copy-link', 'Copy Link', { kind: 'link', ...linked });
  }
  return menu.result;
}

// a commit against its first parent, or a range whose head is a commit; the uncommitted changes and a range to the working tree have no links
function linkedPlace(place) {
  if (place?.kind === 'commit' && place.parent === place.firstParent) return { commit: place.hash };
  if (place?.kind === 'range' && place.head !== null) return { commit: place.head, base: place.base };
  return null;
}

function builder() {
  const result = { items: [], actions: new Map() };
  return {
    result,
    add(id, title, action, enabled = true, shortcut = undefined) {
      result.items.push(shortcut === undefined ? { id, title, enabled } : { id, title, enabled, shortcut });
      result.actions.set(id, action);
    },
    copy() {
      result.items.push({ copy: true });
    },
    separator() {
      result.items.push({ separator: true });
    },
  };
}

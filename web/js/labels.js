/** The ref labels the log and the details pane show on commits, with the marks of other worktrees, and the worktree switcher's labels. */

/** @typedef {{ branches: Map<string, { path: string, locked: string|null }>,
               detached: { hash: string, path: string, locked: string|null }[] }} WorktreeMarks */
/** @typedef {{ kind: 'changes'|'head'|'current'|'local'|'remote'|'tag'|'worktree', text: string, title: string, worktree: boolean,
               ref: string|null, worktreePath: string|null, count: number|null }} Label */
/** @typedef {{ path: string, label: string, current: boolean }} WorktreeOption */
/** @typedef {{ hash: string, path: string, count: number }} WorktreeChanges */

const NO_MARKS = { branches: new Map(), detached: [] };

/** The worktrees other than the window's own (`root`), without bare, prunable or unborn ones. */
export function worktreeMarks(worktrees, root) {
  const branches = new Map();
  const detached = [];
  for (const { path, head, branch, detached: isDetached, bare, locked, prunable } of worktrees) {
    if (path === root || bare || prunable || head === null) continue;
    if (branch !== null) branches.set(branch, { path, locked });
    else if (isDetached) detached.push({ hash: head, path, locked });
  }
  return { branches, detached };
}

/** The worktree switcher's options: worktrees except bare and prunable ones, in list order; `hidden` with fewer than two. */
export function worktreeOptions(worktrees, root) {
  const options = worktrees
    .filter((worktree) => !worktree.bare && !worktree.prunable)
    .map(({ path, branch, detached, locked }) => {
      const parts = [folderName(path)];
      if (branch !== null) parts.push(branch.replace(/^refs\/heads\//, ''));
      else if (detached) parts.push('detached');
      if (locked !== null) parts.push('locked');
      return { path, label: parts.join(' · '), current: path === root };
    });
  return { hidden: options.length < 2, options };
}

/** The other worktrees' detached HEADs, deduplicated, in list order, for the All branches log. */
export function detachedHeads(marks) {
  return [...new Set(marks.detached.map((entry) => entry.hash))];
}

/** The changes marks of a worktrees reply's overview, or of none (null), counting the page's own worktree (`root`) with its `own` HEAD and count. */
export function changesOf(overview, root, own) {
  const entries = overview?.worktrees ?? [{ path: root }];
  return entries.flatMap((entry) => {
    const isOwn = entry.path === root;
    if (!isOwn && (entry.prunable || entry.error !== null)) return [];
    const { head, count } = isOwn ? own : { head: entry.head, count: entry.uncommitted };
    return head !== null && count > 0 ? [{ hash: head, path: entry.path, count }] : [];
  });
}

/** The labels each commit shows, by hash: the changes marks first, then HEAD and the refs; `ref`, `worktreePath` and `count` serve their menus. */
export function refLabels(refs, head, marks = NO_MARKS, changes = []) {
  const labels = new Map();
  const add = (hash, label) => labels.set(hash, [...(labels.get(hash) ?? []), { worktree: false, ref: null, worktreePath: null, count: null, ...label }]);
  for (const { hash, path, count } of changes) {
    const title = `${count} ${count === 1 ? 'uncommitted change' : 'uncommitted changes'} in ${path}`;
    add(hash, { kind: 'changes', text: String(count), title, worktreePath: path, count });
  }
  if (head.hash !== null && head.ref === null) add(head.hash, { kind: 'head', text: 'HEAD', title: 'HEAD (detached)' });
  for (const ref of refs) if (ref.current) add(ref.hash, { kind: 'current', text: ref.short, title: `${ref.name} (HEAD)`, ref: ref.name });
  for (const { hash, path, locked } of marks.detached) {
    const lock = lockText(locked);
    add(hash, { kind: 'worktree', text: folderName(path), title: `Detached HEAD of the worktree at ${path}${lock && ` (${lock})`}`, worktreePath: path });
  }
  for (const [kind, labelKind] of [['branch', 'local'], ['remote', 'remote'], ['tag', 'tag']]) {
    for (const ref of refs) {
      if (ref.kind !== kind || ref.current) continue;
      const checkedOut = kind === 'branch' ? marks.branches.get(ref.name) : undefined;
      const lock = lockText(checkedOut?.locked ?? null);
      const title = checkedOut === undefined ? ref.name : `${ref.name} (checked out in ${checkedOut.path}${lock && `, ${lock}`})`;
      add(ref.hash, { kind: labelKind, text: ref.short, title, worktree: checkedOut !== undefined, ref: ref.name, worktreePath: checkedOut?.path ?? null });
    }
  }
  return labels;
}

function lockText(locked) {
  if (locked === null) return '';
  return locked === '' ? 'locked' : `locked: ${locked}`;
}

/** A worktree's folder name, the last component of its path. */
export function folderName(path) {
  return path.split('/').filter((part) => part !== '').at(-1) ?? path;
}

/** The ref labels the log and the details pane show on commits, with the marks of other worktrees, and the worktree switcher's labels. */

/** @typedef {{ branches: Map<string, { path: string, locked: string|null }>,
               detached: { hash: string, path: string, locked: string|null }[] }} WorktreeMarks */
/** @typedef {{ kind: 'head'|'current'|'local'|'remote'|'tag'|'worktree', text: string, title: string, worktree: boolean }} Label */
/** @typedef {{ path: string, label: string, current: boolean }} WorktreeOption */

const NO_MARKS = { branches: new Map(), detached: [] };
const STATE_LABELS = { needsYou: 'needs you', working: 'working', done: 'done', idle: 'idle' };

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

/** The worktree switcher's options: worktrees except bare and prunable ones, in list order, with their agent state; `hidden` with fewer than two. */
export function worktreeOptions(worktrees, root, statuses = new Map()) {
  const options = worktrees
    .filter((worktree) => !worktree.bare && !worktree.prunable)
    .map(({ path, branch, detached, locked }) => {
      const parts = [folderName(path)];
      if (branch !== null) parts.push(branch.replace(/^refs\/heads\//, ''));
      else if (detached) parts.push('detached');
      if (locked !== null) parts.push('locked');
      const status = statuses.get(path);
      if (status !== undefined) parts.push(STATE_LABELS[status.state]);
      return { path, label: parts.join(' · '), current: path === root };
    });
  return { hidden: options.length < 2, options };
}

/** The other worktrees' detached HEADs, deduplicated, in list order, for the All branches log. */
export function detachedHeads(marks) {
  return [...new Set(marks.detached.map((entry) => entry.hash))];
}

/** The labels each commit shows, by hash. */
export function refLabels(refs, head, marks = NO_MARKS) {
  const labels = new Map();
  const add = (hash, label) => labels.set(hash, [...(labels.get(hash) ?? []), { worktree: false, ...label }]);
  if (head.hash !== null && head.ref === null) add(head.hash, { kind: 'head', text: 'HEAD', title: 'HEAD (detached)' });
  for (const ref of refs) if (ref.current) add(ref.hash, { kind: 'current', text: ref.short, title: `${ref.name} (HEAD)` });
  for (const { hash, path, locked } of marks.detached) {
    const lock = lockText(locked);
    add(hash, { kind: 'worktree', text: folderName(path), title: `Detached HEAD of the worktree at ${path}${lock && ` (${lock})`}` });
  }
  for (const [kind, labelKind] of [['branch', 'local'], ['remote', 'remote'], ['tag', 'tag']]) {
    for (const ref of refs) {
      if (ref.kind !== kind || ref.current) continue;
      const checkedOut = kind === 'branch' ? marks.branches.get(ref.name) : undefined;
      const lock = lockText(checkedOut?.locked ?? null);
      const title = checkedOut === undefined ? ref.name : `${ref.name} (checked out in ${checkedOut.path}${lock && `, ${lock}`})`;
      add(ref.hash, { kind: labelKind, text: ref.short, title, worktree: checkedOut !== undefined });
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

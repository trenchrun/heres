/** The worktree overview popover's header and rows, from the `worktrees` reply. */

import { formatDate, shortHash } from './format.js';
import { folderName } from './labels.js';

/** @typedef {{ label: string, command: string }} Hint */
/** @typedef {{ enabled: boolean, reason: string|null, missing: boolean }} Removal */
/** @typedef {{ path: string, title: string, branch: string, head: string|null, current: boolean, switchable: boolean, reviewable: boolean, stats: string,
    agent: { state: string, text: string }|null, description: string|null, notes: string[], remove: Removal|null, hints: Hint[], error: string|null }} Row */

/** The header when no base branch exists. */
export const NO_BASE = "No base branch: origin/HEAD, main and master don't exist";
const OVERLAP_PATHS = 5;
const OWN_WORKTREE = 'Switch to another worktree to remove this one.';
const STATE_LABELS = { needsYou: 'needs you', working: 'working', done: 'done', idle: 'idle' };

/** The popover's header and rows from the worktrees reply's overview; `root` is the page's worktree, `nowMs`, `locale` and `timeZone` date the activity,
    `statuses`, from `worktreeStatuses`, gives each row its worktree's agent state, and `busy`, a running action's reason, disables Remove. */
export function overviewRows(overview, root, nowMs, { statuses = new Map(), locale, timeZone, busy = null } = {}) {
  const base = overview.base?.name ?? null;
  const rows = overview.worktrees.map((entry) => {
    const comparison = entry.comparison?.mergeBase == null ? null : entry.comparison;
    const status = statuses.get(entry.path);
    return {
      path: entry.path,
      title: folderName(entry.path),
      branch: branchText(entry),
      head: entry.head,
      current: entry.path === root,
      switchable: !entry.prunable && entry.path !== root,
      reviewable: comparison !== null,
      stats: statsText(entry, comparison, nowMs, { locale, timeZone }),
      agent: status === undefined ? null : { state: status.state, text: STATE_LABELS[status.state] },
      description: entry.description,
      notes: notes(entry, base),
      remove: removal(entry, root, busy),
      hints: entry.hints.filter(({ kind }) => kind === 'unlock').map(({ command }) => ({ label: 'Copy unlock command', command })),
      error: entry.error,
    };
  });
  return { header: base === null ? NO_BASE : `Compared with ${base}`, rows };
}

function removal({ path, hints }, root, busy) {
  const hint = hints.find(({ kind }) => kind === 'remove' || kind === 'prune');
  if (hint === undefined) return null;
  const reason = path === root ? OWN_WORKTREE : busy;
  return { enabled: reason === null, reason, missing: hint.kind === 'prune' };
}

function branchText({ head, branch }) {
  if (head === null) return 'no commits yet';
  return branch === null ? 'detached' : branch.replace(/^refs\/heads\//, '');
}

function statsText(entry, comparison, nowMs, dateOptions) {
  const parts = [];
  if (comparison !== null) {
    parts.push(`↑${comparison.ahead} ↓${comparison.behind}`, comparison.files === 1 ? '1 file' : `${comparison.files} files`);
  }
  if (entry.uncommitted !== null) parts.push(entry.uncommitted === 0 ? 'clean' : `${entry.uncommitted} uncommitted`);
  if (entry.lastActivity !== null) parts.push(formatDate(entry.lastActivity, nowMs, dateOptions));
  return parts.join(' · ');
}

function notes(entry, base) {
  const notes = [];
  const merged = entry.comparison?.merged ?? null;
  if (merged?.by === 'content') notes.push(`Its changes are in ${base} (${shortHash(merged.commit)})`);
  if (merged?.by === 'ancestry') notes.push(`All its commits are in ${base}`);
  if (entry.upstreamGone) notes.push('Upstream gone');
  if (entry.locked !== null) notes.push(entry.locked === '' ? 'Locked' : `Locked: ${entry.locked}`);
  if (entry.prunable) notes.push('Folder missing');
  for (const { path, paths } of entry.overlaps) {
    const rest = paths.length - OVERLAP_PATHS;
    notes.push(`Shares ${paths.slice(0, OVERLAP_PATHS).join(', ')}${rest > 0 ? ` and ${rest} more` : ''} with ${folderName(path)}`);
  }
  return notes;
}

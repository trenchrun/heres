/** The worktree overview popover's header and rows, from the `worktrees` reply. */

import { formatDate, shortHash } from './format.js';
import { folderName } from './labels.js';
import { WORDS, fill } from './words.js';

/** @typedef {{ label: string, command: string }} Hint */
/** @typedef {{ enabled: boolean, reason: string|null, missing: boolean }} Removal */
/** @typedef {{ path: string, title: string, branch: string, head: string|null, current: boolean, switchable: boolean, reviewable: boolean, stats: string,
    agent: { state: string, text: string }|null, description: string|null, notes: string[], remove: Removal|null, hints: Hint[], error: string|null }} Row */

/** The header when no base branch exists, in git terms. */
export const NO_BASE = WORDS.gitTerms.overview.noBase;
const OVERLAP_PATHS = 5;
const STATE_LABELS = { needsYou: 'needs you', working: 'working', done: 'done', idle: 'idle' };

/** The popover's header and rows from the worktrees reply's overview; `root` is the page's worktree, `nowMs`, `locale` and `timeZone` date the activity,
    `statuses`, from `worktreeStatuses`, gives each row its worktree's agent state, and `busy`, a running action's reason, disables Remove. */
export function overviewRows(overview, root, nowMs, { statuses = new Map(), locale, timeZone, busy = null } = {}, words) {
  const texts = words.overview;
  const base = overview.base?.name ?? null;
  const rows = overview.worktrees.map((entry) => {
    const comparison = entry.comparison?.mergeBase == null ? null : entry.comparison;
    const status = statuses.get(entry.path);
    return {
      path: entry.path,
      title: folderName(entry.path),
      branch: branchText(entry, texts),
      head: entry.head,
      current: entry.path === root,
      switchable: !entry.prunable && entry.path !== root,
      reviewable: comparison !== null,
      stats: statsText(entry, comparison, nowMs, { locale, timeZone }, texts),
      agent: status === undefined ? null : { state: status.state, text: STATE_LABELS[status.state] },
      description: entry.description,
      notes: notes(entry, base, texts),
      remove: removal(entry, root, busy, texts),
      hints: entry.hints.filter(({ kind }) => kind === 'unlock').map(({ command }) => ({ label: 'Copy unlock command', command })),
      error: entry.error,
    };
  });
  return { header: base === null ? texts.noBase : `Compared with ${base}`, rows };
}

function removal({ path, hints }, root, busy, texts) {
  const hint = hints.find(({ kind }) => kind === 'remove' || kind === 'prune');
  if (hint === undefined) return null;
  const reason = path === root ? texts.ownWorktree : busy;
  return { enabled: reason === null, reason, missing: hint.kind === 'prune' };
}

function branchText({ head, branch }, texts) {
  if (head === null) return texts.noCommits;
  return branch === null ? texts.detached : branch.replace(/^refs\/heads\//, '');
}

function statsText(entry, comparison, nowMs, dateOptions, texts) {
  const parts = [];
  if (comparison !== null) {
    parts.push(`↑${comparison.ahead} ↓${comparison.behind}`, comparison.files === 1 ? '1 file' : `${comparison.files} files`);
  }
  if (entry.uncommitted !== null) parts.push(entry.uncommitted === 0 ? texts.clean : fill(texts.uncommitted, { count: entry.uncommitted }));
  if (entry.lastActivity !== null) parts.push(formatDate(entry.lastActivity, nowMs, dateOptions));
  return parts.join(' · ');
}

function notes(entry, base, texts) {
  const notes = [];
  const merged = entry.comparison?.merged ?? null;
  if (merged?.by === 'content') notes.push(fill(texts.contentMerged, { base, version: shortHash(merged.commit) }));
  if (merged?.by === 'ancestry') notes.push(fill(texts.ancestryMerged, { base }));
  if (entry.upstreamGone) notes.push(texts.upstreamGone);
  if (entry.locked !== null) notes.push(entry.locked === '' ? 'Locked' : `Locked: ${entry.locked}`);
  if (entry.prunable) notes.push('Folder missing');
  for (const { path, paths } of entry.overlaps) {
    const rest = paths.length - OVERLAP_PATHS;
    notes.push(`Shares ${paths.slice(0, OVERLAP_PATHS).join(', ')}${rest > 0 ? ` and ${rest} more` : ''} with ${folderName(path)}`);
  }
  return notes;
}

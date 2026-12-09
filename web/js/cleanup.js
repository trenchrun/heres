/** The Clean Up overlay's decisions: its sections and ticks from the `cleanupCandidates` reply, the `cleanUp` request, and the results. */

import { shortHash } from './format.js';
import { folderName } from './labels.js';
import { NO_BASE } from './overview.js';

/** @typedef {{ id: string, kind: 'worktree'|'branch', section: 'worktrees'|'branches'|'check', title: string, detail: string,
    ticked: boolean, enabled: boolean, reason: string|null, tiedTo: string|null, target: object }} CleanupItem */

const SHOWN = 'Shown in this window: switch to another worktree to remove it';
const SESSION = 'A Claude Code session is open in it';

/** The overlay's header, note and items from the `cleanupCandidates` reply; `root` is the page's worktree, `statuses` from `worktreeStatuses`. */
export function cleanupItems(candidates, root, { statuses = new Map() } = {}) {
  const base = candidates.base?.name ?? null;
  const worktrees = candidates.worktrees.map((worktree) => worktreeItem(worktree, base, root, statuses.has(worktree.path)));
  const byPath = new Map(worktrees.map((item) => [item.target.path, item]));
  const branches = candidates.branches.map((branch) => branchItem(branch, base, byPath.get(branch.worktree) ?? null));
  // Check first lists its worktrees before its branches; the other sections keep the reply's order
  const items = [...worktrees, ...branches.filter((item) => item.section !== 'check'), ...branches.filter((item) => item.section === 'check')];
  return { header: base === null ? NO_BASE : `Compared with ${base}`, note: uncheckedNote(candidates.unchecked), items };
}

/** The items after the user ticks or unticks one; a disabled item stays as it is. */
export function toggleItem(items, id, ticked) {
  const toggled = items.find((item) => item.id === id);
  if (toggled === undefined || !toggled.enabled) return items;
  return items.map((item) => {
    if (item.id === id) return { ...item, ticked };
    if (item.tiedTo !== id) return item;
    return ticked ? { ...item, ticked: item.section !== 'check', enabled: true, reason: null } : withoutWorktree(item, toggled);
  });
}

/** The `cleanUp` request for the ticked, enabled items. */
export function cleanupRequest(items) {
  const chosen = items.filter((item) => item.ticked && item.enabled);
  return {
    worktrees: chosen.filter((item) => item.kind === 'worktree').map(({ target: { path, head } }) => ({ path, head })),
    branches: chosen.filter((item) => item.kind === 'branch').map(({ target: { name, tip } }) => ({ name, tip })),
  };
}

/** The primary button's label, and whether it runs: not with nothing ticked, nor while `busy`, a running action's reason, says why. */
export function cleanupButton(items, busy) {
  const { worktrees, branches } = cleanupRequest(items);
  const count = worktrees.length + branches.length;
  return {
    label: count === 0 ? 'Clean Up' : `Clean Up ${count} ${count === 1 ? 'Item' : 'Items'}`,
    enabled: count > 0 && busy === null,
    reason: busy,
  };
}

/** Each item's result line and the footer's summary, from the `cleanUp` reply. */
export function cleanupResults(items, reply) {
  const lines = new Map();
  let removed = 0;
  let deleted = 0;
  let failed = 0;
  for (const { path, error } of reply.worktrees) {
    const item = items.find((candidate) => candidate.kind === 'worktree' && candidate.target.path === path);
    lines.set(item?.id ?? `worktree:${path}`, error === null ? { done: true, text: 'Removed' } : { done: false, text: error });
    if (error === null) removed++;
    else failed++;
  }
  for (const { name, tip, error } of reply.branches) {
    const item = items.find((candidate) => candidate.kind === 'branch' && candidate.target.name === name);
    lines.set(item?.id ?? `branch:${name}`, error === null ? { done: true, text: `Deleted (was ${shortHash(tip)})` } : { done: false, text: error });
    if (error === null) deleted++;
    else failed++;
  }
  const parts = [];
  if (removed > 0) parts.push(`removed ${removed} ${removed === 1 ? 'worktree' : 'worktrees'}`);
  if (deleted > 0) parts.push(`deleted ${deleted} ${deleted === 1 ? 'branch' : 'branches'}`);
  const done = parts.length === 0 ? '' : `${capitalized(parts.join(' and '))}.`;
  const summary = [done, failed > 0 ? `${failed} failed.` : ''].filter((part) => part !== '').join(' ');
  return { lines, summary, failure: failed > 0 };
}

function worktreeItem({ path, branch, head, reason, merged, upstream, unmerged }, base, root, session) {
  const why = reason === 'folderMissing' ? 'Folder missing'
    : reason === 'upstreamGone' ? goneText(upstream, unmerged, base) : mergedText(merged, base);
  const detail = [branch === null ? 'detached' : shortName(branch), why, ...(session ? [SESSION] : [])].join(' · ');
  const shown = path === root;
  const check = session || reason === 'upstreamGone';
  return {
    id: `worktree:${path}`,
    kind: 'worktree',
    section: check ? 'check' : 'worktrees',
    title: folderName(path),
    detail,
    ticked: !check && !shown,
    enabled: !shown,
    reason: shown ? SHOWN : null,
    tiedTo: null,
    target: { path, head },
  };
}

function branchItem({ name, tip, reason, merged, upstream, unmerged }, base, worktree) {
  const why = reason === 'upstreamGone' ? goneText(upstream, unmerged, base) : mergedText(merged, base);
  const tie = worktree === null ? [] : [`Checked out in ${worktree.title}: removed with it`];
  const section = reason === 'upstreamGone' || worktree?.section === 'check' ? 'check' : 'branches';
  const item = {
    id: `branch:${name}`,
    kind: 'branch',
    section,
    title: shortName(name),
    detail: [shortHash(tip), why, ...tie].join(' · '),
    ticked: section !== 'check',
    enabled: true,
    reason: null,
    tiedTo: worktree?.id ?? null,
    target: { name, tip },
  };
  if (worktree?.reason === SHOWN) return { ...item, ticked: false, enabled: false, reason: SHOWN };
  return worktree !== null && !worktree.ticked ? withoutWorktree(item, worktree) : item;
}

function uncheckedNote(count) {
  if (count === 0) return null;
  return count === 1 ? "1 older branch wasn't checked for squash merges." : `${count} older branches weren't checked for squash merges.`;
}

function withoutWorktree(item, worktree) {
  return { ...item, ticked: false, enabled: false, reason: `Removed only with ${worktree.title}` };
}

function mergedText(merged, base) {
  return merged.by === 'content' ? `Its changes are in ${base} (${shortHash(merged.commit)})` : `All its commits are in ${base}`;
}

function goneText(upstream, unmerged, base) {
  const gone = `Upstream ${shortName(upstream)} is gone`;
  if (unmerged === null || base === null) return gone;
  return `${gone} · ${unmerged} ${unmerged === 1 ? 'commit' : 'commits'} not in ${base}`;
}

function shortName(name) {
  return name.replace(/^refs\/(heads|remotes)\//, '');
}

function capitalized(text) {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

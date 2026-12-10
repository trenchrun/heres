/** The Clean Up overlay's decisions: its sections and ticks from the `cleanupCandidates` reply, the `cleanUp` request, and the results. */

import { shortHash } from './format.js';
import { folderName } from './labels.js';
import { fill } from './words.js';

/** @typedef {{ id: string, kind: 'worktree'|'branch', section: 'worktrees'|'branches'|'check', title: string, detail: string,
    ticked: boolean, enabled: boolean, reason: string|null, tiedTo: string|null, target: object }} CleanupItem */

const SESSION = 'A Claude Code session is open in it';

/** The overlay's header, note and items from the `cleanupCandidates` reply; `root` is the page's worktree, `statuses` from `worktreeStatuses`. */
export function cleanupItems(candidates, root, { statuses = new Map() }, words) {
  const base = candidates.base?.name ?? null;
  const worktrees = candidates.worktrees.map((worktree) => worktreeItem(worktree, base, root, statuses.has(worktree.path), words));
  const byPath = new Map(worktrees.map((item) => [item.target.path, item]));
  const branches = candidates.branches.map((branch) => branchItem(branch, base, byPath.get(branch.worktree) ?? null, words));
  // Check first lists its worktrees before its branches; the other sections keep the reply's order
  const items = [...worktrees, ...branches.filter((item) => item.section !== 'check'), ...branches.filter((item) => item.section === 'check')];
  const note = candidates.unchecked === 0 ? null : fill(words.cleanup.unchecked, { count: candidates.unchecked });
  return { header: base === null ? words.overview.noBase : `Compared with ${base}`, note, items };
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
export function cleanupResults(items, reply, words) {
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
  if (removed > 0) parts.push(fill(words.cleanup.removed, { count: removed }));
  if (deleted > 0) parts.push(fill(words.cleanup.deleted, { count: deleted }));
  const done = parts.length === 0 ? '' : `${capitalized(parts.join(' and '))}.`;
  const summary = [done, failed > 0 ? `${failed} failed.` : ''].filter((part) => part !== '').join(' ');
  return { lines, summary, failure: failed > 0 };
}

function worktreeItem({ path, branch, head, reason, merged, upstream, unmerged }, base, root, session, words) {
  const why = reason === 'folderMissing' ? 'Folder missing'
    : reason === 'upstreamGone' ? goneText(upstream, unmerged, base, words) : mergedText(merged, base, words);
  const detail = [branch === null ? words.overview.detached : shortName(branch), why, ...(session ? [SESSION] : [])].join(' · ');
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
    reason: shown ? words.cleanup.shown : null,
    tiedTo: null,
    target: { path, head },
  };
}

function branchItem({ name, tip, reason, merged, upstream, unmerged }, base, worktree, words) {
  const why = reason === 'upstreamGone' ? goneText(upstream, unmerged, base, words) : mergedText(merged, base, words);
  const tie = worktree === null ? [] : [fill(words.cleanup.checkedOutIn, { title: worktree.title })];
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
  // only the shown worktree is disabled, and its branch takes its reason
  if (worktree?.enabled === false) return { ...item, ticked: false, enabled: false, reason: worktree.reason };
  return worktree !== null && !worktree.ticked ? withoutWorktree(item, worktree) : item;
}

function withoutWorktree(item, worktree) {
  return { ...item, ticked: false, enabled: false, reason: `Removed only with ${worktree.title}` };
}

function mergedText(merged, base, words) {
  if (merged.by !== 'content') return fill(words.overview.ancestryMerged, { base });
  return fill(words.overview.contentMerged, { base, version: shortHash(merged.commit) });
}

function goneText(upstream, unmerged, base, words) {
  const gone = fill(words.cleanup.upstreamGone, { upstream: shortName(upstream) });
  if (unmerged === null || base === null) return gone;
  return `${gone} · ${fill(words.cleanup.notInBase, { count: unmerged, base })}`;
}

function shortName(name) {
  return name.replace(/^refs\/(heads|remotes)\//, '');
}

function capitalized(text) {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

/** Decides which online drafts the timeline lays out, and where each version is: only in a draft, not online yet, or online. */

import { mainBranch } from './timeline.js';
import { fill } from './words.js';

/** @typedef {{ ref: string|null, hash: string }} Branch */
/** @typedef {'draft'|'notOnline'|'online'} Place */

// the most tips a combinedDrafts request takes
const TIPS_LIMIT = 100;
const ONLINE_DRAFTS_LIMIT = 12;
const DRAFT_TRACKS = new Set(['draft', 'onlineDraft']);
const SITE_TEXTS = { draft: 'draftSite', online: 'onlineSite' };

/** The online copy's main branch: origin/HEAD's, else the main branch's upstream on a remote, else null. */
export function onlineMain(refs, originHead, upstreams) {
  const remote = (name) => refs.find((ref) => ref.kind === 'remote' && ref.name === name);
  const found = remote(originHead) ?? remote(upstreams.get(mainBranch(refs, originHead)?.ref));
  return found ? { ref: found.name, hash: found.hash } : null;
}

/** The `combinedDrafts` params for the drafts, local, detached or online, that neither main branch reaches, the 100 newest; null with nothing to ask. */
export function draftTips({ commits, refs, worktrees, main, online }) {
  const bases = [...new Set([main?.hash, online?.hash].filter(Boolean))];
  if (bases.length === 0) return null;
  const reached = reachedFrom(commits, bases);
  const detached = worktrees.slice(1).filter((worktree) => worktree.detached && !worktree.bare && !worktree.prunable);
  const heads = new Set([...refs.filter((ref) => ref.kind !== 'tag').map((ref) => ref.hash), ...detached.map((worktree) => worktree.head)]);
  const tips = newestFirst(commits.filter(({ hash }) => heads.has(hash) && !reached.has(hash))).slice(0, TIPS_LIMIT);
  return tips.length === 0 ? null : { bases, tips: tips.map(({ hash }) => hash) };
}

/** The remote branches to lay out, newest first: the 12 newest with versions no local branch or base has; none until `combined`, the reply's, is known. */
export function onlineDrafts(refs, commits, combined) {
  if (combined === null) return [];
  const local = refs.filter((ref) => ref.kind === 'branch').map((ref) => ref.hash);
  const reached = reachedFrom(commits, [...Object.keys(combined), ...local]);
  const held = new Set(Object.values(combined).flat());
  const drafts = new Map();
  for (const ref of refs) {
    if (ref.kind === 'remote' && !reached.has(ref.hash) && !held.has(ref.hash)) drafts.set(ref.hash, [...(drafts.get(ref.hash) ?? []), ref]);
  }
  return newestFirst(commits.filter(({ hash }) => drafts.has(hash))).flatMap(({ hash }) => drafts.get(hash)).slice(0, ONLINE_DRAFTS_LIMIT);
}

/** What the last check tells of the drafts: the online ones to lay out, those in `shown` while another check runs, and `versionPlace`'s fields. */
export function checkedDrafts({ asked, last, refs, commits, shown }) {
  if (asked === null || last === null) return { drafts: [], tips: [], combined: null };
  const { bases, tips } = last.asked;
  const answered = JSON.stringify(asked) === JSON.stringify(last.asked);
  const stays = ({ name, hash }) => (answered ? tips.includes(hash) : shown.has(name));
  const drafts = onlineDrafts(refs.filter((ref) => ref.kind !== 'remote' || stays(ref)), commits, last.combined);
  // an answer is about a main branch's version, so it no longer tells once one moved
  const holds = JSON.stringify(asked.bases) === JSON.stringify(bases);
  return { drafts, tips: holds ? tips : [], combined: holds ? last.combined : null };
}

/** Where a version is, or null when that isn't known; `tips` and `combined` are the `combinedDrafts` params' and reply's, `combined` null without a reply. */
export function versionPlace({ hash, timeline, commits, main, online, tips, combined }) {
  const isIn = (heads) => isReached(commits, heads, hash);
  const inMain = online === null ? null : 'notOnline';
  if (online !== null && isIn([online.hash])) return 'online';
  if (main !== null && isIn([main.hash])) return inMain;
  const card = timeline.cards[timeline.rows.get(hash)];
  const track = card?.kind === 'version' ? timeline.tracks.find(({ id }) => id === card.track) : undefined;
  if (combined === null || !DRAFT_TRACKS.has(track?.kind)) return null;
  if (online !== null && isIn(combined[online.hash])) return 'online';
  if (main !== null && isIn(combined[main.hash])) return inMain;
  // a track's first version is its draft's tip, which goes unchecked past the request's limit
  const tip = timeline.cards.find(({ kind, track: id }) => kind === 'version' && id === track.id).hash;
  return tips.includes(tip) ? 'draft' : null;
}

/** A place's line on a version's card, naming the main branches in git terms; null for no place. */
export function placeText({ place, website, main, online }, words) {
  if (place === null) return null;
  const short = (branch) => branch?.ref?.replace(/^refs\/(heads|remotes)\//, '') ?? words.labels.head;
  return fill(words.place[(website && SITE_TEXTS[place]) || place], { main: short(main), base: short(online ?? main) });
}

/** The hashes of the heads and of every commit they reach in the log. */
export function reachedFrom(commits, heads) {
  // the log lists children before their parents, so one pass finds them
  const reached = new Set(heads);
  for (const { hash, parents } of commits) {
    if (reached.has(hash)) for (const parent of parents) reached.add(parent);
  }
  return reached;
}

function isReached(commits, heads, wanted) {
  const at = commits.findIndex(({ hash }) => hash === wanted);
  return at !== -1 && reachedFrom(commits.slice(0, at), heads).has(wanted);
}

// commits of the same time stay in the log's order
function newestFirst(commits) {
  return commits.toSorted((a, b) => b.time - a.time);
}

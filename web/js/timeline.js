/** Lays out the timeline: the main track, drafts not yet combined as side tracks, combined drafts folded into their merges, Heres' versions and the columns. */

import { agentLine } from './agents.js';
import { draftName, draftWords, onlineDraftName } from './drafts.js';
import { compareWith, versionSummary } from './kept-versions.js';
import { folderName } from './labels.js';
import { splitMessage } from './parse.js';
import { replyLines } from './reply-lines.js';
import { WORDS, fill } from './words.js';

/** @typedef {import('./agents.js').Agent} Agent */
/** @typedef {{ id: string, kind: 'main'|'draft'|'combined'|'range'|'online'|'onlineDraft', name: string, ref: string|null, worktree: string|null,
               column: number, rows: [number, number], start: string|null, combinedBy: string|null }} Track */
// rows: the first and last row it spans, the row of the card it starts from included; start: that card's hash, or null
// combinedBy: the merge that combined a combined draft, or whose combined draft holds the HEAD of a worktree's draft that claims nothing
/** @typedef {{ kind: 'version', hash: string, track: string, row: number, column: number, who: string, agents: Agent[], time: number,
               summary: string, combines: { name: string|null, count: number, expanded: boolean }|null, current: boolean,
               names: string[], tags: string[] }
            | { kind: 'unsaved', path: string, track: string, row: number, column: number, count: number }
            | { kind: 'kept', hash: string, track: string, row: number, column: number, who: string, agent: string|null, time: number,
                summary: string, folder: string, compareWith: string, trigger: string, leftOut: number }
            | { kind: 'pinned', hash: string, row: number, column: 0, who: string, agents: Agent[], time: number, summary: string }} Card */

const COMBINED_SUBJECTS = [
  /^Merge branch '([^']+)'(?: into \S+)?$/,
  /^Merge remote-tracking branch '[^'/]+\/([^']+)'(?: into \S+)?$/,
  /^Merge pull request #\d+ from [^/\s]+\/(\S+)$/,
];
const AGENT_LIST = new Intl.ListFormat('en', { type: 'conjunction' });
const FULL_DATE = new Intl.DateTimeFormat(undefined, { dateStyle: 'full', timeStyle: 'short' });
const ORIGIN = 'refs/remotes/origin/';
const NONE = Object.freeze([]);
const MAIN = 'main';
const ONLINE = 'online';
const CLAUDE = 'Claude';
// a commit's owner: the index of the main track (0), New online or the draft claiming it, or one of these
const UNREACHED = -1;
const COMBINED = -2;
// claimed by the online main branch while its track isn't shown
const HIDDEN = -3;

/** The main track's branch: origin/HEAD's branch as a local branch when it exists, else that remote branch, else main, else master; null without one. */
export function mainBranch(refs, originHead) {
  const byName = new Map(refs.map((ref) => [ref.name, ref]));
  const local = originHead?.startsWith(ORIGIN) ? byName.get(`refs/heads/${originHead.slice(ORIGIN.length)}`) : undefined;
  const found = local ?? byName.get(originHead) ?? byName.get('refs/heads/main') ?? byName.get('refs/heads/master');
  return found ? { ref: found.name, hash: found.hash } : null;
}

/** Who made a commit: its agents' names for an agent commit, else "You" when its email matches `userEmail` ignoring case, else its author. */
export function whoMadeIt(commit, agents, userEmail, words) {
  if (agents.length > 0) return AGENT_LIST.format(agents.map((agent) => agent.name));
  if (userEmail && commit.email.toLowerCase() === userEmail.toLowerCase()) return words.timeline.you;
  return commit.author;
}

/** A selected version's card: who made it with each agent's identity, when in full, its description, replies, and the drafts but `main` and tags naming it. */
export function cardDetails({ commit, agents, labels, userEmail, main }, words) {
  const names = [];
  const tags = [];
  for (const label of labels) {
    if ((label.kind === 'current' || label.kind === 'local') && label.ref !== main) names.push(draftName({ branch: label.ref, folder: null }, words));
    else if (label.kind === 'worktree') names.push(draftName({ branch: null, folder: label.text }, words));
    else if (label.kind === 'tag') tags.push(label.text);
  }
  return {
    who: whoMadeIt({ author: commit.author, email: commit.authorEmail }, agents, userEmail, words),
    identities: agents.map(agentLine),
    when: FULL_DATE.format(commit.authorTime * 1000),
    description: replyLines(splitMessage(commit.message).body).rest,
    replies: replyLines(commit.message).lines.map(({ number, text }) => ({ number, text })),
    names,
    tags,
  };
}

/** What an online track holds, in a sentence for its header's tooltip, naming Get Latest while `getLatest`; null for the other tracks. */
export function trackNote({ kind, ref }, { getLatest }, words) {
  const texts = words.timeline;
  const branch = ref?.replace(/^refs\/remotes\//, '');
  if (kind === 'onlineDraft') return fill(texts.onlineDraftNote, { branch });
  if (kind !== 'online') return null;
  return [fill(texts.onlineNote, { branch }), ...(getLatest ? [texts.onlineGetLatest] : [])].join(' ');
}

/** The draft a merge subject names: Merge branch '<b>', Merge remote-tracking branch '<r>/<b>' or Merge pull request #<n> from <owner>/<b>; else null. */
export function combinedName(subject) {
  for (const pattern of COMBINED_SUBJECTS) {
    const match = pattern.exec(subject);
    if (match) return match[1];
  }
  return null;
}

/**
 * Lays out the timeline's tracks and cards in rows, and the columns they take.
 * `online` holds the online main branch or null, the online drafts to lay out, and whether both are shown.
 */
export function layoutTimeline(
  { commits, agents, refs, head, originHead, worktrees, root, userEmail, unsaved, expanded, range, target, versions = NONE, online = null },
  words,
) {
  const live = worktrees.filter((worktree) => !worktree.bare && !worktree.prunable);
  if (commits.length === 0 && (versions.length === 0 || range)) return { tracks: [], cards: [], columns: 0, rows: new Map(), folders: new Map() };
  const tags = new Map();
  for (const ref of refs) if (ref.kind === 'tag') tags.set(ref.hash, [...(tags.get(ref.hash) ?? []), ref.short]);
  const versionCard = (at, track, row, summary, combines, names) => ({
    kind: 'version',
    hash: commits[at].hash,
    track,
    row,
    column: 0,
    who: whoMadeIt(commits[at], agents[at], userEmail, words),
    agents: agents[at],
    time: commits[at].time,
    summary,
    combines,
    current: commits[at].hash === head.hash,
    names,
    tags: tags.get(commits[at].hash) ?? NONE,
  });

  if (range) {
    const cards = commits.map((commit, at) => versionCard(at, 'range', at, commit.subject, null, NONE));
    const rows = new Map(commits.map((commit, at) => [commit.hash, at]));
    const track = { id: 'range', kind: 'range', name: words.timeline.range, ref: null, worktree: null, column: 0, rows: [0, commits.length - 1] };
    const folders = new Map(live.map(({ path }) => [path, 'range']));
    return { tracks: [{ ...track, start: null, combinedBy: null }], cards, columns: 1, rows, folders };
  }

  const targetVersion = target === null ? undefined : versions.find((version) => version.hash === target);
  const { index, owner, combiner, groups, merges, open, drafts, mainRef, checkedOut } = claimCommits(
    { commits, agents, refs, head, originHead, worktrees, live, target: targetVersion ? targetVersion.base : target, expanded, online },
    words,
  );
  const holder = (at) => commits[combiner[at]].hash;
  const shown = (at) => owner[at] >= 0 || (owner[at] === COMBINED && open.has(holder(at)));
  // the hash of the card a loaded commit shows on: its own, or its merge's while its combined draft is collapsed;
  // a hidden commit's is its nearest shown first-parent ancestor's
  const cardHash = (commit) => {
    let at = commit;
    while (at !== undefined && owner[at] === HIDDEN) at = index.get(commits[at].parents[0]);
    if (at === undefined) return null;
    return shown(at) ? commits[at].hash : owner[at] === COMBINED ? holder(at) : null;
  };
  const startOf = (at) => cardHash(index.get(commits[at].parents[0]));

  const tracks = [];
  const names = new Map();
  for (const { tip, oldest, track } of drafts) {
    if (oldest !== null) {
      tracks.push({ ...track, start: startOf(oldest), combinedBy: null });
      continue;
    }
    const home = cardHash(tip);
    // the tip is hidden and no version it came from is loaded
    if (home === null) continue;
    if (track.worktree !== null) {
      tracks.push({ ...track, start: home, combinedBy: owner[tip] === COMBINED ? holder(tip) : null });
    } else if (owner[tip] !== HIDDEN) {
      const combinedHere = merges.get(index.get(home))?.name ?? null;
      if (combinedHere !== null && draftWords(combinedHere) === draftWords(track.ref)) continue;
      names.set(home, [...(names.get(home) ?? []), track.name]);
    }
  }
  for (const [merge, { name, oldest }] of merges) {
    const hash = commits[merge].hash;
    if (!open.has(hash) || oldest === null) continue;
    const trackName = name === null ? commits[merge].subject : draftWords(name);
    const track = sideTrack({ id: `combined:${hash}`, kind: 'combined', name: trackName, ref: null });
    tracks.push({ ...track, start: startOf(oldest), combinedBy: hash });
  }
  const folderTracks = new Map(tracks.filter((track) => track.worktree !== null).map((track) => [track.worktree, track.id]));
  const folders = new Map(live.map(({ path }) => [path, folderTracks.get(path) ?? MAIN]));
  const trackOf = (at) => (owner[at] === COMBINED ? `combined:${holder(at)}` : groups[owner[at]]);
  const starts = new Map(tracks.map((track) => [track.id, track.start]));
  // a version goes on its folder's track when that track holds its commit's card or starts from it, else on the card's track
  const keptTrack = (version, at) => {
    const own = folders.get(version.folder);
    return own === trackOf(at) || (own !== undefined && starts.get(own) === commits[at].hash) ? own : trackOf(at);
  };
  // the shown commit a version goes above, null without a base, undefined when its base isn't shown
  const placeOf = (version) => {
    if (version.base === null) return null;
    const at = index.get(version.base);
    return at !== undefined && shown(at) ? at : undefined;
  };
  const loose = [];
  const above = new Map();
  for (const version of [...versions].sort((a, b) => b.time - a.time)) {
    const at = placeOf(version);
    if (at === null) loose.push(version);
    else if (at !== undefined) above.set(at, [...(above.get(at) ?? NONE), version]);
  }
  const kept = (version, track, row) => ({
    kind: 'kept',
    hash: version.hash,
    track,
    row,
    column: 0,
    who: version.agent ?? words.timeline.heres,
    agent: version.agent,
    time: version.time,
    summary: versionSummary(version, words),
    folder: version.folder,
    compareWith: compareWith(version, versions),
    trigger: version.trigger,
    leftOut: version.leftOut,
  });

  const cards = [];
  const pinned = target === null ? undefined : index.get(target);
  if (pinned !== undefined && !shown(pinned)) {
    const { hash, subject, time } = commits[pinned];
    const who = whoMadeIt(commits[pinned], agents[pinned], userEmail, words);
    cards.push({ kind: 'pinned', hash, row: 0, column: 0, who, agents: agents[pinned], time, summary: subject });
  }
  if (targetVersion && placeOf(targetVersion) === undefined) {
    const { hash, agent, time } = targetVersion;
    const summary = versionSummary(targetVersion, words);
    cards.push({ kind: 'pinned', hash, row: 0, column: 0, who: agent ?? words.timeline.heres, agents: NONE, time, summary });
  }
  const order = new Map(worktrees.map(({ path }, at) => [path, at]));
  const rank = ({ path }) => (path === root ? -1 : order.get(path) ?? worktrees.length);
  for (const { path, count } of [...unsaved].sort((a, b) => rank(a) - rank(b))) {
    cards.push({ kind: 'unsaved', path, track: folders.get(path) ?? MAIN, row: cards.length, column: 0, count });
  }
  for (const version of loose) cards.push(kept(version, folders.get(version.folder) ?? MAIN, cards.length));
  for (let at = 0; at < commits.length; at++) {
    if (!shown(at)) continue;
    for (const version of above.get(at) ?? NONE) cards.push(kept(version, keptTrack(version, at), cards.length));
    const track = trackOf(at);
    const { hash, subject } = commits[at];
    const merge = merges.get(at);
    const combines = merge && { name: merge.name === null ? null : draftWords(merge.name), count: merge.count, expanded: open.has(hash) };
    const summary = merge?.name ? fill(words.timeline.combined, { name: draftName({ branch: merge.name, folder: null }, words) }) : subject;
    cards.push(versionCard(at, track, cards.length, summary, combines ?? null, names.get(hash) ?? NONE));
  }

  const rows = new Map(cards.filter((card) => card.kind !== 'unsaved').map((card) => [card.hash, card.row]));
  const spans = new Map();
  for (const card of cards) {
    if (card.kind === 'pinned') continue;
    const span = spans.get(card.track);
    if (span) span[1] = card.row;
    else spans.set(card.track, [card.row, card.row]);
  }
  for (const track of tracks) {
    const startRow = track.start === null ? null : rows.get(track.start);
    const [first, last] = spans.get(track.id) ?? [startRow, startRow];
    track.rows = [first, Math.max(last, startRow ?? last)];
  }
  placeColumns(tracks, rows);
  if (spans.has(MAIN)) {
    const branch = refs.find((ref) => ref.name === mainRef)?.short ?? words.labels.head;
    const name = words === WORDS.plainWords ? folderName(worktrees[0]?.path ?? root) : branch;
    const worktree = checkedOut.get(mainRef) ?? null;
    tracks.unshift({ id: MAIN, kind: 'main', name, ref: mainRef, worktree, column: 0, rows: spans.get(MAIN), start: null, combinedBy: null });
  }
  const columns = new Map(tracks.map((track) => [track.id, track.column]));
  for (const card of cards) if (card.kind !== 'pinned') card.column = columns.get(card.track);
  return { tracks, cards, columns: Math.max(0, ...columns.values()) + (tracks.length > 0 ? 1 : 0), rows, folders };
}

// sorts the side tracks by their first row and gives each the leftmost column from 1 that's free over its rows;
// an expanded combined draft also keeps its column free up to its merge, where its line ends
function placeColumns(tracks, rows) {
  const reserved = (track) => [track.kind === 'combined' ? rows.get(track.combinedBy) : track.rows[0], track.rows[1]];
  const order = tracks.map((track) => ({ track, span: reserved(track) })).sort((a, b) => a.span[0] - b.span[0]);
  const ends = [Infinity];
  for (const { track, span } of order) {
    let column = 1;
    while (column < ends.length && ends[column] >= span[0]) column++;
    ends[column] = span[1];
    track.column = column;
  }
  tracks.splice(0, tracks.length, ...order.map(({ track }) => track));
}

// marks each loaded commit's owner: the main track, the merge whose combined draft holds it, the online main branch, or the draft that claims it
function claimCommits({ commits, agents, refs, head, originHead, worktrees, live, target, expanded, online }, words) {
  const index = new Map(commits.map((commit, at) => [commit.hash, at]));
  const owner = new Int32Array(commits.length).fill(UNREACHED);
  const combiner = new Int32Array(commits.length).fill(-1);
  // claims the unreached commits `from` reaches, returning them and the oldest
  const claim = (from, mark, merge) => {
    const stack = [from];
    const claimed = [];
    let oldest = null;
    while (stack.length > 0) {
      const at = stack.pop();
      if (owner[at] !== UNREACHED) continue;
      owner[at] = mark;
      if (mark === COMBINED) combiner[at] = merge;
      claimed.push(at);
      oldest = Math.max(oldest ?? at, at);
      for (const parent of commits[at].parents) {
        const next = index.get(parent);
        if (next !== undefined && owner[next] === UNREACHED) stack.push(next);
      }
    }
    return { claimed, oldest };
  };
  const merges = new Map();
  // claims the unreached commits down the first parents from `hash`, then what their merges combined, returning the oldest of the first
  const claimBranch = (hash, mark) => {
    const chain = [];
    for (let at = index.get(hash); at !== undefined && owner[at] === UNREACHED; at = index.get(commits[at].parents[0])) {
      owner[at] = mark;
      chain.push(at);
    }
    for (const merge of chain.toReversed()) {
      const { parents, subject } = commits[merge];
      if (parents.length < 2) continue;
      let count = 0;
      let oldest = null;
      for (const parent of parents.slice(1)) {
        const at = index.get(parent);
        if (at === undefined) continue;
        const combined = claim(at, mark === HIDDEN ? HIDDEN : COMBINED, merge);
        count += combined.claimed.length;
        if (combined.oldest !== null) oldest = Math.max(oldest ?? combined.oldest, combined.oldest);
      }
      if (mark !== HIDDEN) merges.set(merge, { name: combinedName(subject), count, oldest });
    }
    return chain.at(-1) ?? null;
  };

  const main = mainBranch(refs, originHead);
  const mainRef = main?.ref ?? head.ref;
  claimBranch(main?.hash ?? head.hash, 0);
  const groups = [MAIN];
  const drafts = [];
  if (online?.main) {
    const oldest = claimBranch(online.main.hash, online.shown ? groups.push(ONLINE) - 1 : HIDDEN);
    if (online.shown && oldest !== null) {
      const name = fill(words.timeline.online, { name: online.main.ref.replace(/^refs\/remotes\//, '') });
      drafts.push({ tip: index.get(online.main.hash), oldest, track: sideTrack({ id: ONLINE, kind: 'online', name, ref: online.main.ref }) });
    }
  }

  const open = new Set(expanded);
  const targetAt = target === null ? undefined : index.get(target);
  if (targetAt !== undefined && owner[targetAt] === COMBINED) open.add(commits[combiner[targetAt]].hash);

  const checkedOut = new Map();
  for (const { branch, path } of live) if (branch !== null && !checkedOut.has(branch)) checkedOut.set(branch, path);
  const branches = refs
    .filter((ref) => ref.kind === 'branch' && ref.name !== mainRef)
    .map((ref) => ({ tip: index.get(ref.hash), id: `draft:${ref.name}`, ref: ref.name, worktree: checkedOut.get(ref.name) ?? null, folder: null }));
  const detached = live
    .filter((worktree) => worktree.path !== worktrees[0].path && worktree.detached && worktree.head !== null)
    .map(({ head: tip, path }) => ({ tip: index.get(tip), id: `worktree:${path}`, ref: null, worktree: path, folder: folderName(path) }));
  const candidates = [...branches, ...detached].filter((candidate) => candidate.tip !== undefined).sort((a, b) => a.tip - b.tip);
  for (const { tip, id, ref, worktree, folder } of candidates) {
    const track = sideTrack({ id, kind: 'draft', name: draftName({ branch: ref, folder }, words), ref, worktree });
    const oldest = owner[tip] === UNREACHED ? claim(tip, groups.push(id) - 1).oldest : null;
    drafts.push({ tip, oldest, track });
  }
  for (const { name: ref, hash } of online?.shown ? online.drafts : NONE) {
    const tip = index.get(hash);
    if (tip === undefined || owner[tip] !== UNREACHED) continue;
    const id = `${ONLINE}:${ref}`;
    const { claimed, oldest } = claim(tip, groups.push(id) - 1);
    const byClaude = claimed.some((at) => agents[at].some((agent) => agent.name === CLAUDE));
    drafts.push({ tip, oldest, track: sideTrack({ id, kind: 'onlineDraft', name: onlineDraftName({ ref, byClaude }, words), ref }) });
  }
  return { index, owner, combiner, groups, merges, open, drafts, mainRef, checkedOut };
}

function sideTrack({ id, kind, name, ref, worktree = null }) {
  return { id, kind, name, ref, worktree, column: 0, rows: null };
}

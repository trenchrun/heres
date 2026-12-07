/** Decisions about the checked-out branch and its upstream, and the action gate: the tracking state, which actions can run, and the actions' notices. */

import { shortHash } from './format.js';

const BUSY_LABELS = { fetch: 'Fetching…', pull: 'Pulling…' };
const BUSY_REASONS = {
  fetch: 'A fetch is running.',
  pull: 'A pull is running.',
  download: 'A download is running.',
  remove: 'A worktree is being removed.',
  cleanUp: 'A cleanup is running.',
  checkout: 'A branch switch is running.',
};
const UP_TO_DATE = 'Fetched: everything was up to date.';

/** The checked-out branch's relation to its upstream. */
export function trackingState({ head, refs, upstreams, counts }) {
  if (head.ref === null) return { kind: 'detached' };
  const branch = shortName(head.ref);
  const upstream = upstreams.get(head.ref) ?? null;
  if (upstream === null) return { kind: 'noUpstream', branch };
  if (!refs.some((ref) => ref.name === upstream)) return { kind: 'gone', branch, upstream: shortName(upstream) };
  return { kind: 'tracking', branch, upstream: shortName(upstream), ahead: counts?.ahead ?? null, behind: counts?.behind ?? null };
}

/** The tracking indicator's text and tooltip, muted when there is no upstream to compare with; null for a detached HEAD. */
export function trackingLabel(tracking) {
  const { kind, branch, upstream, ahead, behind } = tracking;
  if (kind === 'detached') return null;
  if (kind === 'noUpstream') return { text: 'No upstream', title: `${branch} has no upstream branch.`, muted: true };
  if (kind === 'gone') return { text: 'Upstream gone', title: `${branch}'s upstream ${upstream} no longer exists.`, muted: true };
  const counts = [ahead > 0 ? `↑${ahead}` : null, behind > 0 ? `↓${behind}` : null].filter(Boolean);
  return { text: [upstream, ...counts].join(' '), title: relation(tracking), muted: false };
}

/** Whether Fetch, Pull, Download, Remove, Clean Up and a branch switch can run, with Fetch's and Pull's labels, and the reason when they can't. */
export function actionStates({ tracking, remotes, running }) {
  const busy = running === null ? null : BUSY_REASONS[running];
  const behind = tracking.kind === 'tracking' ? (tracking.behind ?? 0) : 0;
  const pullReason = busy ?? pullBlocker(tracking);
  return {
    fetch: {
      enabled: busy === null && remotes.length > 0,
      label: running === 'fetch' ? BUSY_LABELS.fetch : 'Fetch',
      reason: busy ?? (remotes.length === 0 ? 'The repository has no remotes to fetch from.' : null),
    },
    pull: {
      enabled: pullReason === null,
      label: running === 'pull' ? BUSY_LABELS.pull : behind > 0 ? `Pull ↓${behind}` : 'Pull',
      reason: pullReason,
      emphasised: pullReason === null && behind > 0,
    },
    download: { enabled: busy === null, reason: busy },
    remove: { enabled: busy === null, reason: busy },
    cleanUp: { enabled: busy === null, reason: busy },
    checkout: { enabled: busy === null, reason: busy },
  };
}

/** Sums up how a fetch changed the remote branches and tags, from the refs before and after it. */
export function fetchNotice(before, after) {
  const parts = [...changes('remote', before, after, ['branch', 'branches']), ...changes('tag', before, after, ['tag', 'tags'])];
  return parts.length === 0 ? UP_TO_DATE : `Fetched ${parts.join(', ')}.`;
}

/** The automatic fetch's notice: null when nothing changed, Fetch's notice when refs changed, a failure notice for git's error. */
export function autoFetchNotice({ before, after, error }) {
  if (error !== null) return { text: `Fetching on open failed: ${error}`, failure: true };
  const text = fetchNotice(before, after);
  return text === UP_TO_DATE ? null : { text, failure: false };
}

/** Says how a pull moved the branch, from its head before and after. */
export function pullNotice({ branch, upstream, before, after }) {
  if (before === after) return `${branch} was already up to date with ${upstream}.`;
  return `Pulled ${upstream}: ${branch} moved from ${shortHash(before)} to ${shortHash(after)}.`;
}

/** Why Pull can't fast-forward the branch a tracking state describes, or null when it can. */
export function pullBlocker({ kind, branch, upstream, ahead, behind }) {
  if (kind === 'detached') return 'HEAD is detached: check out a branch to pull.';
  if (kind === 'noUpstream') return `${branch} has no upstream branch to pull from.`;
  if (kind === 'gone') return `${branch}'s upstream ${upstream} no longer exists.`;
  return ahead > 0 && behind > 0 ? `${branch} has diverged from ${upstream} (↑${ahead} ↓${behind}), and Pull only fast-forwards.` : null;
}

function relation({ branch, upstream, ahead, behind }) {
  if (ahead === null) return `${branch} tracks ${upstream}.`;
  const parts = [ahead > 0 ? `${commits(ahead)} ahead of` : null, behind > 0 ? `${commits(behind)} behind` : null].filter(Boolean);
  if (parts.length === 0) return `${branch} is up to date with ${upstream}, as of the last fetch.`;
  return `${branch} is ${parts.join(' and ')} ${upstream}, as of the last fetch.`;
}

function commits(count) {
  return `${count} ${count === 1 ? 'commit' : 'commits'}`;
}

function changes(kind, before, after, [one, many]) {
  const old = new Map(before.filter((ref) => ref.kind === kind).map((ref) => [ref.name, ref.hash]));
  const now = new Map(after.filter((ref) => ref.kind === kind).map((ref) => [ref.name, ref.hash]));
  const added = [...now.keys()].filter((name) => !old.has(name)).length;
  const updated = [...now].filter(([name, hash]) => old.has(name) && old.get(name) !== hash).length;
  const removed = [...old.keys()].filter((name) => !now.has(name)).length;
  const counts = [[added, 'new'], [updated, 'updated'], [removed, 'removed']].filter(([count]) => count > 0);
  // the first count names the refs, as in "1 new branch, 2 updated"
  return counts.map(([count, change], index) => (index === 0 ? `${count} ${change} ${count === 1 ? one : many}` : `${count} ${change}`));
}

function shortName(name) {
  return name.replace(/^refs\/(heads|remotes|tags)\//, '');
}

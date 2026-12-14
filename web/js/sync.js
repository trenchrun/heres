/** Decisions about the checked-out branch and its upstream, and the action gate: the tracking state, which actions can run, and the actions' notices. */

import { shortHash } from './format.js';
import { fill } from './words.js';

// each running action's busy reason: its words group and key
const BUSY_REASONS = {
  fetch: ['sync', 'busyFetch'],
  pull: ['sync', 'busyPull'],
  getLatest: ['sync', 'busyGetLatest'],
  download: ['sync', 'busyDownload'],
  remove: ['sync', 'busyRemove'],
  cleanUp: ['sync', 'busyCleanUp'],
  checkout: ['sync', 'busyCheckout'],
  getBack: ['versionActions', 'busyGetBack'],
  saveCopy: ['versionActions', 'busySaveCopy'],
};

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
export function trackingLabel(tracking, words) {
  const { kind, branch, upstream, ahead, behind } = tracking;
  const texts = words.sync;
  if (kind === 'detached') return null;
  if (kind === 'noUpstream') return { text: texts.noUpstream, title: fill(texts.noUpstreamTitle, { branch }), muted: true };
  if (kind === 'gone') return { text: texts.gone, title: fill(texts.goneTitle, { branch, upstream }), muted: true };
  const key = ahead === null ? 'unknown' : (countsKey(ahead, behind) ?? 'even');
  return { text: fill(texts[key], { upstream, ahead, behind }), title: relation(tracking, texts), muted: false };
}

/** Whether each action of the gate can run, with Fetch's, Pull's and Get latest's labels, and the reason when it can't. */
export function actionStates({ tracking, remotes, running }, words) {
  const texts = words.sync;
  const busy = running === null ? null : words[BUSY_REASONS[running][0]][BUSY_REASONS[running][1]];
  const behind = tracking.kind === 'tracking' ? (tracking.behind ?? 0) : 0;
  const pullReason = busy ?? pullBlocker(tracking, words);
  const fetchReason = busy ?? (remotes.length === 0 ? texts.noRemotes : null);
  const latestCount = running !== 'getLatest' && pullsAfterFetch(tracking);
  return {
    fetch: {
      enabled: fetchReason === null,
      label: running === 'fetch' ? texts.fetching : texts.fetch,
      reason: fetchReason,
    },
    pull: {
      enabled: pullReason === null,
      label: running === 'pull' ? texts.pulling : behind > 0 ? fill(texts.pullBehind, { count: behind }) : texts.pull,
      reason: pullReason,
      emphasised: pullReason === null && behind > 0,
    },
    getLatest: {
      enabled: fetchReason === null,
      label: running === 'getLatest' ? texts.gettingLatest : latestCount ? fill(texts.getLatestBehind, { count: behind }) : texts.getLatest,
      reason: fetchReason,
      emphasised: fetchReason === null && latestCount,
    },
    download: { enabled: busy === null, reason: busy },
    remove: { enabled: busy === null, reason: busy },
    cleanUp: { enabled: busy === null, reason: busy },
    checkout: { enabled: busy === null, reason: busy },
    getBack: { enabled: busy === null, reason: busy },
    saveCopy: { enabled: busy === null, reason: busy },
  };
}

/** Sums up how a fetch changed the remote branches and tags, from the refs before and after it. */
export function fetchNotice(before, after, words) {
  const texts = words.sync;
  const parts = fetchChanges(before, after, texts);
  return parts.length === 0 ? texts.nothingFetched : fill(texts.fetched, { changes: parts.join(', ') });
}

/** The automatic fetch's notice: null when nothing changed, Fetch's notice when refs changed, a failure notice for git's error. */
export function autoFetchNotice({ before, after, error }, words) {
  if (error !== null) return { text: fill(words.sync.autoFetchFailed, { error }), failure: true };
  const text = fetchNotice(before, after, words);
  return text === words.sync.nothingFetched ? null : { text, failure: false };
}

/** Whether Get latest pulls after its fetch: a tracking branch behind its upstream and not ahead of it. */
export function pullsAfterFetch(tracking) {
  return tracking.kind === 'tracking' && tracking.behind > 0 && tracking.ahead === 0;
}

// pull: pullNotice's input with the count of versions it brings, or null when it didn't run; blocker: pullBlocker's reason after the fetch, or null
/** Get latest's notice from the refs around its fetch, the fetch's error, and its pull when one ran: { text, failure }. */
export function getLatestNotice({ before, after, fetchError, pull, pullError, blocker }, words) {
  const texts = words.sync;
  if (fetchError !== null) return { text: fill(texts.latestFetchFailed, { error: fetchError }), failure: true };
  if (pullError !== null) return { text: fill(texts.latestPullFailed, { error: pullError }), failure: true };
  if (pull === null || pull.before === pull.after) {
    const pulled = pull === null ? blocker : pullNotice(pull, words);
    return { text: [fetchNotice(before, after, words), pulled].filter((text) => text !== null).join(' '), failure: false };
  }
  // the upstream's own update is the versions the pull brought in
  const others = (refs) => refs.filter((ref) => !(ref.kind === 'remote' && ref.short === pull.upstream));
  const parts = fetchChanges(others(before), others(after), texts);
  const { branch, upstream, count } = pull;
  const moved = fill(texts.latestPulled, { branch, upstream, count, from: shortHash(pull.before), to: shortHash(pull.after) });
  return { text: [...(parts.length === 0 ? [] : [fill(texts.fetched, { changes: parts.join(', ') })]), moved].join(' '), failure: false };
}

/** Says how a pull moved the branch, from its head before and after. */
export function pullNotice({ branch, upstream, before, after }, words) {
  if (before === after) return fill(words.sync.alreadyUpToDate, { branch, upstream });
  return fill(words.sync.pulled, { upstream, branch, from: shortHash(before), to: shortHash(after) });
}

/** Why Pull can't fast-forward the branch a tracking state describes, or null when it can. */
export function pullBlocker({ kind, branch, upstream, ahead, behind }, words) {
  const texts = words.sync;
  if (kind === 'detached') return texts.detachedPull;
  if (kind === 'noUpstream') return fill(texts.noUpstreamPull, { branch });
  if (kind === 'gone') return fill(texts.goneTitle, { branch, upstream });
  return ahead > 0 && behind > 0 ? fill(texts.diverged, { branch, upstream, ahead, behind }) : null;
}

function fetchChanges(before, after, texts) {
  const branches = (count) => fill(texts.branches, { count });
  return [...changes('remote', before, after, branches), ...changes('tag', before, after, (count) => (count === 1 ? 'tag' : 'tags'))];
}

function countsKey(ahead, behind) {
  if (ahead > 0) return behind > 0 ? 'aheadBehind' : 'ahead';
  return behind > 0 ? 'behind' : null;
}

function relation({ branch, upstream, ahead, behind }, texts) {
  if (ahead === null) return fill(texts.tracks, { branch, upstream });
  const key = { ahead: 'aheadOf', behind: 'behindOf', aheadBehind: 'aheadAndBehind' }[countsKey(ahead, behind)] ?? 'upToDate';
  return fill(texts[key], { branch, upstream, ahead: fill(texts.commits, { count: ahead }), behind: fill(texts.commits, { count: behind }) });
}

function changes(kind, before, after, noun) {
  const old = new Map(before.filter((ref) => ref.kind === kind).map((ref) => [ref.name, ref.hash]));
  const now = new Map(after.filter((ref) => ref.kind === kind).map((ref) => [ref.name, ref.hash]));
  const added = [...now.keys()].filter((name) => !old.has(name)).length;
  const updated = [...now].filter(([name, hash]) => old.has(name) && old.get(name) !== hash).length;
  const removed = [...old.keys()].filter((name) => !now.has(name)).length;
  const counts = [[added, 'new'], [updated, 'updated'], [removed, 'removed']].filter(([count]) => count > 0);
  // the first count names the refs, as in "1 new branch, 2 updated"
  return counts.map(([count, change], index) => (index === 0 ? `${count} ${change} ${noun(count)}` : `${count} ${change}`));
}

function shortName(name) {
  return name.replace(/^refs\/(heads|remotes|tags)\//, '');
}

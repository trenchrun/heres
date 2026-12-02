import { createBridge, latest } from './bridge.js';
import { createDetailsView } from './details-view.js';
import { blobIds, classify, uncommittedBlobIds } from './diff-model.js';
import { findPatch, parsePatch } from './diff-parse.js';
import { selectedLines, targetPositions } from './diff-selection.js';
import { createDiffView } from './diff-view.js';
import { createFilesView } from './files-view.js';
import { filterCommits, scopeOptions } from './filter.js';
import { shortHash } from './format.js';
import { layoutGraph } from './graph.js';
import { createLogView } from './log-view.js';
import { followTarget, navigationStep } from './navigate.js';
import { createPanes } from './panes.js';
import {
  parseAheadBehind,
  parseBlobs,
  parseChanges,
  parseCommit,
  parseLog,
  parseRefs,
  parseRemotes,
  parseUncommitted,
  parseUpstreams,
  parseWorking,
} from './parse.js';
import { actionStates, fetchNotice, pullNotice, trackingState } from './sync.js';
import { createSyncView } from './sync-view.js';
import { followUncommitted, toggleState, uncommittedSummary } from './uncommitted.js';

const SHARE_DELAY = 300;
const NO_SELECTION = { commit: null, parent: null, file: null, lines: [], truncated: false, uncommitted: false };
const SENT_NOTICE = 'Selection sent to your agent.';
const bridge = createBridge(window.location);
const scopeSelect = document.querySelector('#scope');
const followHead = document.querySelector('#follow-head');
const uncommittedToggle = document.querySelector('#uncommitted');
const uncommittedBadge = uncommittedToggle.querySelector('.uncommitted-badge');
const uncommittedWarning = uncommittedToggle.querySelector('.uncommitted-warning');
const search = document.querySelector('#search');
const notice = document.querySelector('#notice');
const panes = createPanes(document.querySelector('.panes'), { onChange: saveSplits });
const details = createDetailsView(document.querySelector('#details'), {
  onSelectParent: selectParent,
  onCopy: (text) => bridge.request('copyText', { text }),
});
const diff = createDiffView(document.querySelector('#diff'), { onLayoutChange: saveLayout, onSelectLines: selectLines });
const files = createFilesView(document.querySelector('#files'), {
  onSelectFile: selectFile,
  onSelectParent: (index) => loadChanges(state.selected, index),
});
const log = createLogView(document.querySelector('#log'), { onSelect: selectCommit, onChoose: chooseCommit });
const sync = createSyncView(document.querySelector('#sync'), document.querySelector('#sync-error'), {
  onFetch: () => runAction('fetch'),
  onPull: () => runAction('pull'),
  onDismissError: () => {
    state.actionError = null;
    showSync();
  },
});

const state = {
  ready: false,
  scope: 'all',
  raw: null,
  commits: [],
  byHash: new Map(),
  head: null,
  refs: null,
  upstreams: null,
  remotes: [],
  counts: null,
  countsKey: null,
  countsFailure: null,
  running: null,
  downloading: null,
  finished: null,
  actionError: null,
  options: [],
  selected: null,
  details: null,
  target: null,
  uncommittedTarget: null,
  lineTarget: null,
  patch: null,
  mode: false,
  uncommitted: null,
  uncommittedError: null,
  listed: null,
  file: null,
  shown: null,
  report: { ...NO_SELECTION },
  shared: null,
  shareFailure: null,
};
let shareTimer;
let fileLoads = 0;

const fetchHistory = latest(async (scope) => {
  const refs = await bridge.request('refs');
  const options = scopeOptions(parseRefs(refs).refs);
  const available = options.some((option) => option.value === scope) ? scope : 'all';
  return { refs, log: await bridge.request('log', { scope: available }), options, scope: available };
});
const fetchDetails = latest(async (hash) => (hash === null ? null : parseCommit(await bridge.request('commit', { hash }))));
const fetchChanges = latest(async (hash, parent) => (hash === null ? null : parseChanges(await bridge.request('changes', { hash, parent }))));
const fetchCounts = latest(async (upstream) => parseAheadBehind(await bridge.request('aheadBehind', { upstream })));
const sendSelection = latest((report) => bridge.request('setSelection', report));
const fetchUncommitted = latest(async () => {
  const reply = await bridge.request('uncommitted');
  return { ...parseUncommitted(reply), key: [reply.head, reply.status, reply.diffIndex].join('\0') };
});
// the uncommitted changes' diffs compare `parent`, HEAD or "empty", with the working tree
const fetchDiff = latest(async (change, { uncommitted, hash, parent }) => {
  if (change === null) return null;
  if (uncommitted) return uncommittedDiff(change, parent);
  // blobs for every change, not only binary ones: an LFS pointer without a diff driver diffs as text
  const ids = blobIds(change);
  const [patch, blobs] = await Promise.all([
    bridge.request('fileDiff', { hash, parent, path: change.path, oldPath: change.oldPath }),
    ids.length === 0 ? null : bridge.request('blobs', { ids }),
  ]);
  return shownDiff(change, patch.diff, blobs);
});

// `key` holds what the diff shows, so a reload redraws it only when that changed
async function uncommittedDiff(change, parent) {
  const key = JSON.stringify(change);
  if (change.repository) return { change, file: null, result: { state: 'repository' }, key };
  const ids = change.untracked ? [] : uncommittedBlobIds(change);
  const [patch, blobs] = await Promise.all([
    change.untracked
      ? bridge.request('untrackedDiff', { path: change.path })
      : bridge.request('uncommittedDiff', { parent, path: change.path, oldPath: change.oldPath }),
    ids.length === 0 ? null : bridge.request('blobs', { ids }),
  ]);
  return { ...shownDiff(change, patch.diff, blobs, parseWorking(patch)), key: [key, patch.diff, patch.working].join('\0') };
}

function shownDiff(change, diff, blobs, working) {
  const file = findPatch(parsePatch(diff), change.path);
  if (file === null) throw new Error(`git diff returned no patch for ${change.path}.`);
  return { change, file, result: classify(change, file, blobs === null ? new Map() : parseBlobs(blobs), diff.length, working) };
}

async function start() {
  log.showLoading();
  try {
    const [info, prefs] = await Promise.all([bridge.request('repoInfo'), bridge.request('prefs')]);
    document.title = info.name;
    if (typeof prefs.repo.scope === 'string') state.scope = prefs.repo.scope;
    followHead.checked = prefs.repo.followHead === true;
    diff.setLayout(prefs.global.diffLayout === 'split' ? 'split' : 'unified');
    panes.set(prefs.repo.splits);
  } catch (error) {
    log.showError(error.message, start);
    return;
  }
  state.ready = true;
  await takeNavigation();
  // focusing clears a selection outside the log, so it comes before the mode's diff can show a target's lines
  log.focus();
  loadUncommitted();
  await load();
}

async function load() {
  try {
    const history = await fetchHistory(state.scope);
    const { raw } = state;
    if (!raw || raw.refs.forEachRef !== history.refs.forEachRef || raw.refs.head !== history.refs.head || raw.log !== history.log.log) {
      showHistory(history);
    }
    updateTracking(history.refs);
  } catch (error) {
    Object.assign(state, { raw: null, upstreams: null });
    log.showError(error.message, () => {
      log.showLoading();
      load();
    });
    finishAction(false);
    showSync();
    return;
  }
  finishAction(true);
  showSync();
  if (state.target !== null) navigate();
}

function showHistory(history) {
  const { refs, head } = parseRefs(history.refs);
  const { commits, truncated } = parseLog(history.log);
  const graph = layoutGraph(commits);
  const byHash = new Map(commits.map((commit) => [commit.hash, commit]));
  Object.assign(state, { raw: { refs: history.refs, log: history.log.log }, refs: { refs, head }, commits, byHash, scope: history.scope });
  showScopes(history.options);
  log.setData({ commits, graph, refs, head, truncated, limit: history.log.limit });
  applyFilter();
  // the selection survived the reload, but its refs and which parents are loaded may have changed
  if (!state.mode && state.details !== null && state.details.hash === log.selected()) showDetails();
  // the branch in the mode's summary may have changed
  if (state.mode) showSummary();
  const followed = followTarget({ enabled: followHead.checked, previousHead: state.head, head: head.hash, isLoaded: (hash) => state.byHash.has(hash) });
  state.head = head.hash;
  if (followed === null) return;
  if (state.mode) leaveMode(followed);
  else showCommit(followed);
}

function updateTracking(reply) {
  state.upstreams = parseUpstreams(reply);
  state.remotes = parseRemotes(reply);
  // the counts depend only on HEAD and its upstream, so they hold until the refs or upstreams change
  const key = [reply.forEachRef, reply.head, reply.upstreams].join('\n');
  if (key !== state.countsKey) Object.assign(state, { counts: null, countsKey: key });
  if (syncStates().tracking.kind === 'tracking') loadCounts(state.upstreams.get(state.refs.head.ref));
}

async function loadCounts(upstream) {
  try {
    state.counts = await fetchCounts(upstream);
    if (state.countsFailure !== null && notice.textContent === state.countsFailure) notice.textContent = '';
    state.countsFailure = null;
  } catch (error) {
    state.counts = null;
    state.countsFailure = `The ahead/behind counts couldn't be read: ${error.message}`;
    notice.textContent = state.countsFailure;
  }
  showSync();
}

function syncStates() {
  if (state.upstreams === null) return { tracking: null, actions: null };
  const tracking = trackingState({ ...state.refs, upstreams: state.upstreams, counts: state.counts });
  return { tracking, actions: actionStates({ tracking, remotes: state.remotes, running: state.running }) };
}

function showSync() {
  sync.show({ ...syncStates(), error: state.actionError });
}

// load() finishes the action: the reload started here, or a refresh that supersedes it
async function runAction(name) {
  const { tracking, actions } = syncStates();
  if (actions === null) {
    notice.textContent = "The history hasn't loaded yet.";
    return;
  }
  if (!actions[name].enabled) {
    notice.textContent = actions[name].reason;
    return;
  }
  const before = { refs: state.refs.refs, head: state.refs.head.hash, tracking };
  Object.assign(state, { running: name, actionError: null });
  notice.textContent = '';
  showSync();
  let error = null;
  try {
    await bridge.request(name);
  } catch (failure) {
    error = failure.message;
  }
  state.finished = { name, before, error };
  load();
}

function finishAction(loaded) {
  const { finished } = state;
  if (finished === null) return;
  Object.assign(state, { finished: null, running: null });
  const { name, before, error } = finished;
  if (error !== null) {
    state.actionError = error;
  } else if (loaded && name === 'fetch') {
    notice.textContent = fetchNotice(before.refs, state.refs.refs);
  } else if (loaded) {
    const { branch, upstream } = before.tracking;
    notice.textContent = pullNotice({ branch, upstream, before: before.head, after: state.refs.head.hash });
  }
}

// a commit target waits for the history to load, and an uncommitted one turns the mode on and waits for the next load of the changes
async function takeNavigation() {
  try {
    const target = await bridge.request('takeNavigation');
    if (target.commit === undefined && target.uncommitted !== true) return false;
    const uncommitted = target.uncommitted === true;
    Object.assign(state, { target: uncommitted ? null : target, uncommittedTarget: uncommitted ? target : null });
    notice.textContent = '';
    if (uncommitted && !state.mode) enterMode();
    return true;
  } catch (error) {
    notice.textContent = `What to show couldn't be read: ${error.message}`;
    return false;
  }
}

async function navigateToPending() {
  if (!(await takeNavigation())) return;
  if (state.uncommittedTarget !== null) loadUncommitted();
  else load();
}

// runs on the loaded history; widening the scope reloads, and the reload runs it again
function navigate() {
  const target = state.target;
  const step = navigationStep(target.commit, { isLoaded: (hash) => state.byHash.has(hash), scope: state.scope, isFilteredOut });
  if (step.kind === 'widen') {
    state.scope = 'all';
    scopeSelect.value = 'all';
    load();
    saveScope();
    return;
  }
  state.target = null;
  // kept until the target file's diff shows
  state.lineTarget = step.kind === 'missing' || target.lines === undefined ? null : { commit: target.commit, file: target.file, lines: target.lines };
  if (step.kind === 'missing') {
    notice.textContent = `Commit ${shortHash(target.commit)} isn't in the loaded history: no branch or tag reaches it, or it's past the commit limit.`;
    return;
  }
  if (step.clearFilter) clearSearch();
  if (state.mode) leaveMode(target.commit);
  else log.select(target.commit);
  log.focus();
  // supersedes the changes request log.select just made, so the changes shown are the ones preferring the file
  if (target.file !== undefined) loadChanges(state.selected, 0, target.file);
}

function showScopes(options) {
  if (JSON.stringify(options) !== JSON.stringify(state.options)) {
    state.options = options;
    const groups = new Map();
    scopeSelect.replaceChildren();
    for (const { value, label, group } of options) {
      if (group !== null && !groups.has(group)) {
        groups.set(group, Object.assign(document.createElement('optgroup'), { label: group }));
        scopeSelect.append(groups.get(group));
      }
      (groups.get(group) ?? scopeSelect).append(new Option(label, value));
    }
  }
  scopeSelect.value = state.scope;
}

function applyFilter() {
  log.setFilter(search.value.trim() === '' ? null : filterCommits(state.commits, search.value));
}

function clearSearch() {
  search.value = '';
  applyFilter();
}

function isFilteredOut(hash) {
  return search.value.trim() !== '' && filterCommits([state.byHash.get(hash)], search.value).length === 0;
}

function showCommit(hash) {
  if (isFilteredOut(hash)) clearSearch();
  log.select(hash);
}

// the log's own reloads change nothing in the panes while the mode is on
function selectCommit(hash) {
  if (state.mode) return;
  state.selected = state.byHash.get(hash) ?? null;
  state.details = null;
  files.setCommit(state.selected && { hash: state.selected.hash, parents: state.selected.parents });
  loadDetails(state.selected?.hash ?? null);
  loadChanges(state.selected, 0);
}

async function loadDetails(hash) {
  if (hash === null) details.clear();
  else details.showLoading();
  try {
    const loaded = await fetchDetails(hash);
    if (state.mode) return;
    state.details = loaded;
    if (state.details !== null) showDetails();
  } catch (error) {
    if (!state.mode) details.showError(error.message);
  }
}

function showDetails() {
  details.setCommit(state.details, { labels: log.labels(state.details.hash), isLoaded: (hash) => state.byHash.has(hash) });
}

async function loadChanges(commit, index, preferred = null) {
  updateReport({ commit: commit?.hash ?? null, parent: commit === null ? null : (commit.parents[index] ?? 'empty'), uncommitted: false });
  try {
    // a root commit has no parents and compares with the empty tree
    const changes = await fetchChanges(commit?.hash ?? null, commit?.parents[index] ?? 'empty');
    if (state.mode) return;
    if (changes !== null && !files.setChanges(changes, index, preferred)) {
      state.lineTarget = null;
      notice.textContent = `${preferred} isn't changed in ${shortHash(commit.hash)}.`;
    }
  } catch (error) {
    if (state.mode) return;
    state.lineTarget = null;
    if (error.code === 'contentsNotDownloaded') showNotDownloaded({ commit, index, preferred }, error.message);
    else files.showError(error.message);
  }
}

// a commit and parent selected again while they download show Downloading…
function showNotDownloaded(target, text, failed = false) {
  const busy = samePair(state.downloading, pairOf(target));
  files.showDownload({ text: busy ? 'Downloading…' : text, error: failed, busy, onDownload: () => downloadContents(target) });
}

async function downloadContents(target) {
  const { actions } = syncStates();
  if (actions === null) {
    notice.textContent = "The history hasn't loaded yet.";
    return;
  }
  if (!actions.download.enabled) {
    notice.textContent = actions.download.reason;
    return;
  }
  const pair = pairOf(target);
  Object.assign(state, { running: 'download', downloading: pair });
  const busy = syncStates().actions.download.reason;
  notice.textContent = '';
  showSync();
  showNotDownloaded(target, '');
  let error = null;
  try {
    await bridge.request('download', pair);
  } catch (failure) {
    error = failure.message;
  }
  Object.assign(state, { running: null, downloading: null });
  showSync();
  // an action clicked during the download left the busy reason, and no result notice replaces it
  if (notice.textContent === busy) notice.textContent = '';
  if (!samePair({ hash: state.report.commit, parent: state.report.parent }, pair)) return;
  if (error === null) loadChanges(target.commit, target.index, target.preferred);
  else showNotDownloaded(target, error, true);
}

function pairOf({ commit, index }) {
  return { hash: commit.hash, parent: commit.parents[index] ?? 'empty' };
}

function samePair(a, b) {
  return a !== null && a.hash === b.hash && a.parent === b.parent;
}

function selectParent(hash) {
  if (!state.byHash.has(hash)) return;
  showCommit(hash);
  log.focus();
}

// in the mode, the file whose diff is shown loads again in place, redrawn only when what it shows changed
async function selectFile(change, parent) {
  const { mode } = state;
  const load = ++fileLoads;
  const reload = mode && change !== null && state.shown !== null && sameFile(state.shown.change, change);
  updateReport({ file: change && { path: change.path, oldPath: change.oldPath } });
  state.file = mode ? change : null;
  if (!reload) {
    state.shown = null;
    if (change === null) diff.clear();
    else diff.showLoading(change);
  }
  const hash = mode ? null : (state.selected?.hash ?? null);
  try {
    const shown = await fetchDiff(change, { uncommitted: mode, hash, parent });
    // a reply that settled before a later file's request started still resumes here after it
    if (shown === null || state.mode !== mode || load !== fileLoads) return;
    if (reload && shown.key === state.shown.key) return;
    state.patch = shown.file;
    if (reload) diff.update(shown.change, shown.file, shown.result);
    else diff.show(shown.change, shown.file, shown.result, takeLineTarget(hash, shown));
    state.shown = mode ? shown : null;
  } catch (error) {
    if (state.mode !== mode || load !== fileLoads) return;
    Object.assign(state, { lineTarget: null, shown: null });
    diff.showError(change, error.message);
  }
}

function sameFile(a, b) {
  return a.path === b.path && a.oldPath === b.oldPath;
}

// loads the uncommitted changes, whether or not the mode is on, for the toggle's count
async function loadUncommitted() {
  const previousCount = state.uncommitted?.changes.length ?? null;
  try {
    state.uncommitted = await fetchUncommitted();
    state.uncommittedError = null;
  } catch (error) {
    state.uncommittedError = error;
  }
  showToggle();
  const count = state.uncommitted?.changes.length ?? 0;
  if (state.uncommittedTarget !== null) showUncommittedTarget();
  else if (followUncommitted({ enabled: followHead.checked, mode: state.mode, previousCount, count, selected: log.selected(), head: state.head })) enterMode();
  else if (state.mode) showUncommitted();
}

// clears `listed` and `shown`, so the files pane selects the target's file and its diff shows afresh, taking the line target
function showUncommittedTarget() {
  const { file = null, lines } = state.uncommittedTarget;
  Object.assign(state, { uncommittedTarget: null, listed: null, shown: null, lineTarget: lines === undefined ? null : { commit: null, file, lines } });
  const listed = showUncommitted(file);
  const changes = state.uncommittedError === null ? state.uncommitted.changes : null;
  if (changes !== null && changes.length === 0) notice.textContent = 'There are no uncommitted changes.';
  else if (changes !== null && !listed) notice.textContent = `${file} has no uncommitted changes.`;
  if (changes === null || changes.length === 0 || !listed) state.lineTarget = null;
}

function showToggle() {
  const { badge, title, warning } = toggleState({ changes: state.uncommitted?.changes ?? null, error: state.uncommittedError });
  uncommittedToggle.setAttribute('aria-pressed', String(state.mode));
  uncommittedToggle.title = title;
  uncommittedBadge.textContent = badge;
  uncommittedBadge.hidden = badge === '';
  uncommittedWarning.hidden = !warning;
}

function enterMode() {
  Object.assign(state, { mode: true, listed: null, shown: null, file: null });
  log.setInactive(true);
  showToggle();
  showUncommitted();
}

// turns the mode off on a commit: the log's selected one, or another it selects
function leaveMode(hash) {
  Object.assign(state, { mode: false, uncommittedTarget: null, listed: null, shown: null, file: null });
  log.setInactive(false);
  showToggle();
  if (hash === log.selected()) selectCommit(hash);
  else showCommit(hash);
}

function toggleMode() {
  if (state.mode) leaveMode(log.selected());
  else enterMode();
}

function chooseCommit(hash) {
  if (state.mode) leaveMode(hash);
}

// shows the latest load in the mode's panes: the files pane redraws when the outputs changed, else the shown diff loads again
// selects `preferred` when the files pane redraws; false when the changes don't list it
function showUncommitted(preferred = null) {
  const loaded = state.uncommitted;
  const base = loaded === null ? null : (loaded.head ?? 'empty');
  updateReport({ commit: null, parent: base, uncommitted: true });
  showSummary();
  if (state.uncommittedError !== null) {
    state.listed = null;
    files.showError(state.uncommittedError.message);
  } else if (loaded === null) {
    files.setCommit(null);
  } else if (loaded.key !== state.listed) {
    state.listed = loaded.key;
    return files.setUncommitted(loaded.changes, base, preferred);
  } else if (state.file !== null) {
    selectFile(state.file, base);
  }
  return preferred === null;
}

// a failed load keeps the summary of the last changes read
function showSummary() {
  const loaded = state.uncommitted;
  const ref = state.refs?.head.ref ?? null;
  const branch = ref === null ? null : ref.replace(/^refs\/heads\//, '');
  if (loaded !== null) details.setUncommitted(uncommittedSummary({ head: loaded.head, branch, changes: loaded.changes }));
  else if (state.uncommittedError !== null) details.showError(state.uncommittedError.message);
  else details.showLoading();
}

// consumes the pending line target with the first diff shown after it, and returns the diff view's target when that diff is the target's file
// in the target's commit, or in the mode for a target whose commit is null
function takeLineTarget(hash, { change, file, result }) {
  const pending = state.lineTarget;
  state.lineTarget = null;
  if (pending === null || hash !== pending.commit || (change.path !== pending.file && change.oldPath !== pending.file)) return null;
  const { side, start, end } = pending.lines;
  const single = start === end;
  const name = `${side === 'old' ? 'old ' : ''}${single ? `line ${start}` : `lines ${start}–${end}`}`;
  const subject = name[0].toUpperCase() + name.slice(1);
  if ((result.state !== 'text' && result.state !== 'large') || file.hunks.length === 0) {
    notice.textContent = `${change.path} has no text diff to select ${name} in.`;
    return null;
  }
  const { positions, shown } = targetPositions(file, pending.lines);
  const context = 'the diff, which shows changed lines and the lines around them';
  if (shown === 'none') {
    notice.textContent = `${subject} ${single ? "isn't" : "aren't"} in ${context}.`;
    return null;
  }
  const notices = shown === 'some' ? [`Only some of ${name} are in ${context}.`] : [];
  if (result.state === 'large') notices.push(`${shown === 'some' ? 'They' : subject} ${single ? 'is' : 'are'} selected once you show the diff.`);
  if (notices.length > 0) notice.textContent = notices.join(' ');
  return { side, positions };
}

function selectLines(positions) {
  updateReport(selectedLines(state.patch, positions));
}

function updateReport(changes) {
  Object.assign(state.report, changes);
  clearTimeout(shareTimer);
  shareTimer = setTimeout(shareSelection, SHARE_DELAY);
}

async function shareSelection() {
  const report = state.report.commit === null && !state.report.uncommitted ? NO_SELECTION : { ...state.report };
  const key = JSON.stringify(report);
  if (key === state.shared) return;
  try {
    await sendSelection(report);
    state.shared = key;
    if (notice.textContent === SENT_NOTICE) notice.textContent = '';
    if (state.shareFailure !== null && notice.textContent === state.shareFailure) notice.textContent = '';
    state.shareFailure = null;
  } catch (error) {
    state.shareFailure = `Your selection couldn't be shared with agents: ${error.message}`;
    notice.textContent = state.shareFailure;
  }
}

// sends the report as shown, lines selected within the selection and share delays included, so the debounced share has nothing left to send
async function sendToAgent() {
  diff.flushSelection();
  if (state.report.commit === null && !state.report.uncommitted) {
    notice.textContent = 'Select a commit or turn on Uncommitted to send it to your agent.';
    return;
  }
  clearTimeout(shareTimer);
  const report = { ...state.report };
  try {
    await bridge.request('sendSelection', report);
    Object.assign(state, { shared: JSON.stringify(report), shareFailure: null });
    notice.textContent = SENT_NOTICE;
  } catch (error) {
    notice.textContent = `Your selection couldn't be sent: ${error.message}`;
  }
}

async function saveLayout(diffLayout) {
  try {
    await bridge.request('setPrefs', { global: { diffLayout } });
    notice.textContent = '';
  } catch (error) {
    notice.textContent = `The diff layout couldn't be saved: ${error.message}`;
  }
}

async function saveScope() {
  try {
    await bridge.request('setPrefs', { repo: { scope: state.scope } });
    return true;
  } catch (error) {
    notice.textContent = `The branch choice couldn't be saved: ${error.message}`;
    return false;
  }
}

async function saveSplits(splits) {
  try {
    await bridge.request('setPrefs', { repo: { splits } });
    notice.textContent = '';
  } catch (error) {
    notice.textContent = `The pane sizes couldn't be saved: ${error.message}`;
  }
}

function focusSearch() {
  search.focus();
  search.select();
}

scopeSelect.addEventListener('change', async () => {
  state.scope = scopeSelect.value;
  load();
  if (await saveScope()) notice.textContent = '';
});

followHead.addEventListener('change', async () => {
  if (followHead.checked && state.byHash.has(state.head)) showCommit(state.head);
  try {
    await bridge.request('setPrefs', { repo: { followHead: followHead.checked } });
    notice.textContent = '';
  } catch (error) {
    notice.textContent = `The Follow HEAD choice couldn't be saved: ${error.message}`;
  }
});

// the toggle takes no focus, so the log keeps it
uncommittedToggle.addEventListener('mousedown', (event) => event.preventDefault());
uncommittedToggle.addEventListener('click', toggleMode);

search.addEventListener('input', applyFilter);
search.addEventListener('keydown', (event) => {
  if (event.key !== 'Escape') return;
  event.preventDefault();
  clearSearch();
  log.focus();
});

document.addEventListener('keydown', (event) => {
  if (!event.metaKey || event.altKey || event.ctrlKey || event.key.toLowerCase() !== 'f') return;
  event.preventDefault();
  focusSearch();
});

// a focused text field keeps ⌘↩ from reaching the menu; a key the page handles doesn't reach it either, so each press sends once
document.addEventListener('keydown', (event) => {
  if (!event.metaKey || event.altKey || event.ctrlKey || event.shiftKey || event.key !== 'Enter') return;
  event.preventDefault();
  sendToAgent();
});

bridge.onEvent((event) => {
  if (event.type === 'refresh' && state.ready) {
    load();
    loadUncommitted();
  }
  if (event.type === 'worktree' && state.ready) loadUncommitted();
  if (event.type === 'command' && event.name === 'toggleUncommitted') toggleMode();
  if (event.type === 'navigate' && state.ready) navigateToPending();
  if (event.type === 'command' && event.name === 'focusSearch') focusSearch();
  if (event.type === 'command' && event.name === 'toggleDiffLayout') diff.toggleLayout();
  if (event.type === 'command' && (event.name === 'fetch' || event.name === 'pull')) runAction(event.name);
  if (event.type === 'command' && event.name === 'sendSelection') sendToAgent();
});

diff.clear();
start();

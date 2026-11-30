import { createBridge, latest } from './bridge.js';
import { createDetailsView } from './details-view.js';
import { classify } from './diff-model.js';
import { findPatch, parsePatch } from './diff-parse.js';
import { createDiffView } from './diff-view.js';
import { createFilesView } from './files-view.js';
import { filterCommits, scopeOptions } from './filter.js';
import { layoutGraph } from './graph.js';
import { createLogView } from './log-view.js';
import { createPanes } from './panes.js';
import { parseBlobs, parseChanges, parseCommit, parseLog, parseRefs } from './parse.js';

const bridge = createBridge(window.location);
const scopeSelect = document.querySelector('#scope');
const search = document.querySelector('#search');
const notice = document.querySelector('#notice');
const panes = createPanes(document.querySelector('.panes'), { onChange: saveSplits });
const details = createDetailsView(document.querySelector('#details'), {
  onSelectParent: selectParent,
  onCopy: (text) => bridge.request('copyText', { text }),
});
const diff = createDiffView(document.querySelector('#diff'), { onLayoutChange: saveLayout });
const files = createFilesView(document.querySelector('#files'), {
  onSelectFile: selectFile,
  onSelectParent: (index) => loadChanges(state.selected, index),
});
const log = createLogView(document.querySelector('#log'), { onSelect: selectCommit });

const state = { ready: false, scope: 'all', raw: null, commits: [], byHash: new Map(), options: [], selected: null, details: null };

const fetchHistory = latest(async (scope) => {
  const refs = await bridge.request('refs');
  const options = scopeOptions(parseRefs(refs).refs);
  const available = options.some((option) => option.value === scope) ? scope : 'all';
  return { refs, log: await bridge.request('log', { scope: available }), options, scope: available };
});
const fetchDetails = latest(async (hash) => (hash === null ? null : parseCommit(await bridge.request('commit', { hash }))));
const fetchChanges = latest(async (hash, parent) => (hash === null ? null : parseChanges(await bridge.request('changes', { hash, parent }))));
const fetchDiff = latest(async (hash, change, parent) => {
  if (change === null) return null;
  // blobs for every change, not only binary ones: an LFS pointer without a diff driver diffs as text
  const ids = [change.oldBlob, change.newBlob].filter((id) => !/^0+$/.test(id));
  const [patch, blobs] = await Promise.all([
    bridge.request('fileDiff', { hash, parent, path: change.path, oldPath: change.oldPath }),
    ids.length === 0 ? null : bridge.request('blobs', { ids }),
  ]);
  const file = findPatch(parsePatch(patch.diff), change.path);
  if (file === null) throw new Error(`git diff returned no patch for ${change.path}.`);
  return { change, file, result: classify(change, file, blobs === null ? new Map() : parseBlobs(blobs), patch.diff.length) };
});

async function start() {
  log.showLoading();
  try {
    const [info, prefs] = await Promise.all([bridge.request('repoInfo'), bridge.request('prefs')]);
    document.title = info.name;
    if (typeof prefs.repo.scope === 'string') state.scope = prefs.repo.scope;
    diff.setLayout(prefs.global.diffLayout === 'split' ? 'split' : 'unified');
    panes.set(prefs.repo.splits);
  } catch (error) {
    log.showError(error.message, start);
    return;
  }
  state.ready = true;
  await load();
  log.focus();
}

async function load() {
  try {
    const history = await fetchHistory(state.scope);
    const { raw } = state;
    if (raw && raw.refs.forEachRef === history.refs.forEachRef && raw.refs.head === history.refs.head && raw.log === history.log.log) return;
    const { refs, head } = parseRefs(history.refs);
    const { commits, truncated } = parseLog(history.log);
    const graph = layoutGraph(commits);
    const byHash = new Map(commits.map((commit) => [commit.hash, commit]));
    Object.assign(state, { raw: { refs: history.refs, log: history.log.log }, commits, byHash, scope: history.scope });
    showScopes(history.options);
    log.setData({ commits, graph, refs, head, truncated, limit: history.log.limit });
    applyFilter();
    // the selection survived the reload, but its refs and which parents are loaded may have changed
    if (state.details !== null && state.details.hash === log.selected()) showDetails();
  } catch (error) {
    state.raw = null;
    log.showError(error.message, () => {
      log.showLoading();
      load();
    });
  }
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

function selectCommit(hash) {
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
    state.details = await fetchDetails(hash);
    if (state.details !== null) showDetails();
  } catch (error) {
    details.showError(error.message);
  }
}

function showDetails() {
  details.setCommit(state.details, { labels: log.labels(state.details.hash), isLoaded: (hash) => state.byHash.has(hash) });
}

async function loadChanges(commit, index) {
  try {
    // a root commit has no parents and compares with the empty tree
    const changes = await fetchChanges(commit?.hash ?? null, commit?.parents[index] ?? 'empty');
    if (changes !== null) files.setChanges(changes, index);
  } catch (error) {
    files.showError(error.message);
  }
}

function selectParent(hash) {
  const parent = state.byHash.get(hash);
  if (!parent) return;
  if (search.value.trim() !== '' && filterCommits([parent], search.value).length === 0) clearSearch();
  log.select(hash);
  log.focus();
}

async function selectFile(change, parent) {
  if (change === null) diff.clear();
  else diff.showLoading(change);
  try {
    const shown = await fetchDiff(state.selected?.hash ?? null, change, parent);
    if (shown !== null) diff.show(shown.change, shown.file, shown.result);
  } catch (error) {
    diff.showError(change, error.message);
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
  try {
    await bridge.request('setPrefs', { repo: { scope: state.scope } });
    notice.textContent = '';
  } catch (error) {
    notice.textContent = `The branch choice couldn't be saved: ${error.message}`;
  }
});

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

bridge.onEvent((event) => {
  if (event.type === 'refresh' && state.ready) load();
  if (event.type === 'command' && event.name === 'focusSearch') focusSearch();
  if (event.type === 'command' && event.name === 'toggleDiffLayout') diff.toggleLayout();
});

diff.clear();
start();

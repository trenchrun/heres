import { createBridge, latest } from './bridge.js';
import { filterCommits, scopeOptions } from './filter.js';
import { layoutGraph } from './graph.js';
import { createLogView } from './log-view.js';
import { parseLog, parseRefs } from './parse.js';

const bridge = createBridge(window.location);
const scopeSelect = document.querySelector('#scope');
const search = document.querySelector('#search');
const notice = document.querySelector('#notice');
const log = createLogView(document.querySelector('#log'));

const state = { ready: false, scope: 'all', raw: null, commits: [], options: [] };

const fetchHistory = latest(async (scope) => {
  const refs = await bridge.request('refs');
  const options = scopeOptions(parseRefs(refs).refs);
  const available = options.some((option) => option.value === scope) ? scope : 'all';
  return { refs, log: await bridge.request('log', { scope: available }), options, scope: available };
});

async function start() {
  log.showLoading();
  try {
    const [info, prefs] = await Promise.all([bridge.request('repoInfo'), bridge.request('prefs')]);
    document.title = info.name;
    if (typeof prefs.repo.scope === 'string') state.scope = prefs.repo.scope;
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
    Object.assign(state, { raw: { refs: history.refs, log: history.log.log }, commits, scope: history.scope });
    showScopes(history.options);
    log.setData({ commits, graph, refs, head, truncated, limit: history.log.limit });
    applyFilter();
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
  search.value = '';
  applyFilter();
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
});

start();

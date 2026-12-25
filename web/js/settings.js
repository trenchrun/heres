/** The Settings page's entry: loads the setup, the modes and the agent settings apart, and sends each change. */

import { createBridge, latest } from './bridge.js';
import { modeRows, modeWords, parseModesReply, resetButton } from './modes-model.js';
import { createModesSection } from './modes-view.js';
import { parseSettingsReply, settingRows } from './settings-model.js';
import { createSettingsView } from './settings-view.js';
import { parseClaudeStatus, parseSetupReply, setupRows } from './setup-model.js';
import { createSetupSection } from './setup-view.js';

const POLL_MS = 3000;
const COPIED_MS = 2000;
const bridge = createBridge(window.location);
const setupSection = createSetupSection({
  onAction: setupAction,
  onCopy: (id, text) => copy(`command:${id}`, id, text),
  onToggle: (id, on) => setUpdateCheck(on),
});
const section = createModesSection({
  onDefaultMode: (mode) => writeModes('defaultMode', 'setDefaultMode', { mode }),
  onShowMode: showMode,
  onChange: (id, value) => writeModes(id, 'setTools', { mode: shownMode, changes: { [id]: value } }),
  onReset: () => writeModes('reset', 'resetTools', { mode: shownMode }),
  onResetModes: resetModes,
});
const view = createSettingsView(document.querySelector('#settings'), {
  setup: setupSection.node,
  modes: section.node,
  onChange: change,
  onReset: reset,
});
let reply = null;
let saveError = null;
let unreadableMessage = '';
let modes = null;
let shownMode = null;
let modesError = null;
let modesUnreadable = '';
// the modes writes in flight, each as the id of its control in the mode it writes
const inFlight = new Set();
// whether the modes reply came or failed, so the setup shows in git terms without it
let modesSettled = false;
let setup = null;
let setupFailure = null;
// the Claude Code status, null while it is read
let claude = null;
// whether Add to Claude App… opened Claude since the setup was read
let claudeAppOpened = false;
const setupBusy = new Set();
const setupErrors = {};
let poll = null;
const requestSetup = latest(() => bridge.request('setup'));

// a pending change shows its value, and the savings that follow from it, until the reply replaces it
function showReady(busy, pending = {}) {
  const rows = settingRows({ ...reply, settings: { ...reply.settings, ...pending } });
  view.show({ kind: 'ready', rows, skillsFailure: reply.skillsFailure, saveError, busy });
}

function showUnreadable(message, busy) {
  unreadableMessage = message;
  view.show({ kind: 'unreadable', message, busy });
}

async function send(kind, params, onFailure) {
  let data;
  try {
    data = await bridge.request(kind, params);
  } catch (error) {
    onFailure(error);
    return;
  }
  try {
    reply = parseSettingsReply(data);
  } catch (error) {
    view.show({ kind: 'failed', message: error.message });
    return;
  }
  saveError = null;
  showReady(false);
}

function change(id, value) {
  showReady(true, { [id]: value });
  send('setSettings', { [id]: value }, (error) => {
    saveError = { id, message: error.message };
    showReady(false);
  });
}

function reset() {
  showUnreadable(unreadableMessage, true);
  send('resetSettings', {}, (error) => showUnreadable(error.message, false));
}

function flightKey(id) {
  return id === 'defaultMode' ? id : `${shownMode} ${id}`;
}

function showModes() {
  const rows = modeRows(modes, shownMode);
  const busy = new Set(['defaultMode', ...rows.map((row) => row.id)].filter((id) => inFlight.has(flightKey(id))));
  if (inFlight.size > 0) busy.add('reset');
  section.show({
    kind: 'ready',
    defaultMode: modes.defaultMode,
    shown: shownMode,
    modes: modes.modes.map((mode) => mode.id),
    rows,
    reset: resetButton(modes, shownMode),
    error: modesError,
    busy,
  });
}

function showModesUnreadable(message, busy) {
  modesUnreadable = message;
  section.show({ kind: 'unreadable', message, busy });
}

// replaces the section's data with a modes reply, showing `shown` or the default mode's tools; false when the reply doesn't parse
function applyModes(data, shown) {
  try {
    modes = parseModesReply(data);
  } catch (error) {
    section.show({ kind: 'failed', message: error.message });
    return false;
  }
  const ids = modes.modes.map((mode) => mode.id);
  shownMode = [shown, modes.defaultMode, ids[0]].find((id) => ids.includes(id));
  modesError = null;
  showModes();
  showSetup();
  return true;
}

function showMode(mode) {
  shownMode = mode;
  modesError = null;
  showModes();
}

async function writeModes(id, kind, params) {
  const key = flightKey(id);
  inFlight.add(key);
  showModes();
  let data;
  try {
    data = await bridge.request(kind, params);
  } catch (error) {
    inFlight.delete(key);
    modesError = { id, message: error.message };
    showModes();
    return;
  }
  inFlight.delete(key);
  applyModes(data, shownMode);
}

async function resetModes() {
  showModesUnreadable(modesUnreadable, true);
  try {
    applyModes(await bridge.request('resetModes'), null);
  } catch (error) {
    showModesUnreadable(error.message, false);
  }
}

async function loadModes() {
  try {
    applyModes(await bridge.request('modes'), null);
  } catch (error) {
    if (error.code === 'modesFailed') showModesUnreadable(error.message, false);
    else section.show({ kind: 'failed', message: error.message });
  }
  modesSettled = true;
  showSetup();
}

// the default mode's vocabulary, git terms while none is chosen or the modes are unreadable, null until the modes reply
function setupWords() {
  if (modes === null) return modesSettled ? 'gitTerms' : null;
  return modes.defaultMode === null ? 'gitTerms' : modeWords(modes, modes.defaultMode);
}

function showSetup() {
  const words = setupWords();
  if (setupFailure !== null) setupSection.show({ kind: 'failed', message: setupFailure });
  else if (setup === null || words === null) setupSection.show({ kind: 'loading' });
  else setupSection.show({ kind: 'ready', rows: setupRows({ setup, claude, words, busy: setupBusy, errors: setupErrors, claudeAppOpened }) });
}

// asks again every few seconds while Apple's installer runs, until git's state changes
async function readSetup() {
  clearTimeout(poll);
  try {
    setup = parseSetupReply(await requestSetup());
    setupFailure = null;
    claudeAppOpened = false;
  } catch (error) {
    setupFailure = error.message;
  }
  showSetup();
  if (setup?.git.state === 'installing' && setupFailure === null) poll = setTimeout(readSetup, POLL_MS);
}

// a status that can't be read shows as a failed status, with Try Again
async function readClaude() {
  try {
    claude = parseClaudeStatus(await bridge.request('claudeStatus'));
  } catch (error) {
    claude = { state: 'failed', version: null, message: error.message, terminal: '', pasteMessage: '' };
  }
  showSetup();
}

// runs an action with its button disabled; a failure shows under the row
async function runSetup(id, row, body) {
  setupBusy.add(id);
  delete setupErrors[row];
  showSetup();
  try {
    await body();
  } catch (error) {
    setupErrors[row] = error.message;
  }
  setupBusy.delete(id);
  showSetup();
}

async function copy(busyId, row, text) {
  delete setupErrors[row];
  try {
    await bridge.request('copyText', { text });
  } catch (error) {
    setupErrors[row] = error.message;
    showSetup();
    return;
  }
  setupBusy.add(busyId);
  showSetup();
  setTimeout(() => {
    setupBusy.delete(busyId);
    showSetup();
  }, COPIED_MS);
}

// the switch shows its new value while the write is in flight, and its old one after a failure
function setUpdateCheck(on) {
  setup = { ...setup, updates: { ...setup.updates, automatic: on } };
  runSetup('setUpdateCheck', 'updates', async () => {
    try {
      setup = parseSetupReply(await bridge.request('setUpdateCheck', { on }));
    } catch (error) {
      setup = { ...setup, updates: { ...setup.updates, automatic: !on } };
      throw error;
    }
  });
}

function setupAction(id) {
  if (id === 'installGitTools') {
    runSetup(id, 'git', async () => {
      await bridge.request('installGitTools');
      await readSetup();
    });
  } else if (id === 'connect' || id === 'reconnect') {
    runSetup(id, 'claude', async () => {
      const reply = await bridge.request('connectClaude');
      if (!reply.cancelled) claude = parseClaudeStatus(reply.status);
    });
  } else if (id === 'copyMessage') {
    copy(id, 'claude', claude.pasteMessage);
  } else if (id === 'retry') {
    runSetup(id, 'claude', readClaude);
  } else if (id === 'checkForUpdates') {
    runSetup(id, 'updates', () => bridge.request('checkForUpdates'));
  } else if (id === 'addToClaudeApp') {
    runSetup(id, 'claudeApp', async () => {
      await bridge.request('addToClaudeApp');
      claudeAppOpened = true;
    });
  } else if (id === 'copyCloudSetup') {
    copy(id, 'cloud', setup.cloud.message);
  }
}

view.show({ kind: 'loading' });
section.show({ kind: 'loading' });
setupSection.show({ kind: 'loading' });
readSetup();
readClaude();
send('settings', {}, (error) => {
  if (error.code === 'settingsFailed') showUnreadable(error.message, false);
  else view.show({ kind: 'failed', message: error.message });
});
loadModes();

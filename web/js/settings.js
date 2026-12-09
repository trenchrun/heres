/** The Settings page's entry: asks for a mode while none is chosen, loads the modes and the agent settings apart, and sends each change as it is made. */

import { createBridge } from './bridge.js';
import { modeRows, parseModesReply, resetButton } from './modes-model.js';
import { createModeQuestion, createModesSection } from './modes-view.js';
import { parseSettingsReply, settingRows } from './settings-model.js';
import { createSettingsView } from './settings-view.js';

const bridge = createBridge(window.location);
const query = new URLSearchParams(window.location.search);
const section = createModesSection({
  onDefaultMode: (mode) => writeModes('defaultMode', 'setDefaultMode', { mode }),
  onShowMode: showMode,
  onChange: (id, value) => writeModes(id, 'setTools', { mode: shownMode, changes: { [id]: value } }),
  onReset: () => writeModes('reset', 'resetTools', { mode: shownMode }),
  onResetModes: resetModes,
});
const view = createSettingsView(document.querySelector('#settings'), {
  first: query.has('first'),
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
}

// the question covers the page until a mode is chosen, which becomes the default and the mode whose tools show
function askForMode() {
  const question = createModeQuestion({
    async onChoose(mode) {
      question.show({ kind: 'saving' });
      let data;
      try {
        data = await bridge.request('setDefaultMode', { mode });
      } catch (error) {
        question.show({ kind: 'failed', message: error.message });
        return;
      }
      applyModes(data, mode);
      view.uncover();
    },
  });
  question.show({ kind: 'asking' });
  view.cover(question.node);
}

view.show({ kind: 'loading' });
section.show({ kind: 'loading' });
send('settings', {}, (error) => {
  if (error.code === 'settingsFailed') showUnreadable(error.message, false);
  else view.show({ kind: 'failed', message: error.message });
});
if (query.has('chooseMode')) askForMode();
else loadModes();

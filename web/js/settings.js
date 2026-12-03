/** The Settings page's entry: loads the agent settings, sends each change as it is made, and resets a file Heres can't read. */

import { createBridge } from './bridge.js';
import { parseSettingsReply, settingRows } from './settings-model.js';
import { createSettingsView } from './settings-view.js';

const bridge = createBridge(window.location);
const view = createSettingsView(document.querySelector('#settings'), {
  first: new URLSearchParams(window.location.search).has('first'),
  onChange: change,
  onReset: reset,
});
let reply = null;
let saveError = null;
let unreadableMessage = '';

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

view.show({ kind: 'loading' });
send('settings', {}, (error) => {
  if (error.code === 'settingsFailed') showUnreadable(error.message, false);
  else view.show({ kind: 'failed', message: error.message });
});

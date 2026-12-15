/** The setup assistant's entry: loads the modes, the setup and Claude Code's status, asks for a mode while none is chosen, then walks the steps. */

import { createBridge, latest } from './bridge.js';
import { modeWords, parseModesReply } from './modes-model.js';
import { createSetupAssistantView } from './setup-assistant-view.js';
import { parseClaudeStatus, parseSetupReply, setupSteps, setupWindowTitle } from './setup-model.js';

const POLL_MS = 3000;
const COPIED_MS = 2000;
const bridge = createBridge(window.location);
const reason = new URLSearchParams(window.location.search).get('reason') ?? 'first';
const view = createSetupAssistantView(document.querySelector('#setup'), {
  onButton: stepButton,
  onAction: rowAction,
  onCopy: (id, text) => copy(`command:${id}`, id, text),
  onToggle: (id, on) => setUpdateCheck(on),
  onChoose: chooseMode,
  onRetry: load,
});
const requestSetup = latest(() => bridge.request('setup'));
let modes = null;
let setup = null;
let claude = null;
// whether Add to Claude App… opened Claude since the setup was read
let claudeAppOpened = false;
let question = { kind: 'asking' };
// the ids of the steps built once a mode gives the words, and the index of the one shown
let shown = null;
let index = 0;
const busy = new Set();
const errors = {};
let poll = null;

function show() {
  let steps;
  try {
    const words = modes.defaultMode === null ? null : modeWords(modes, modes.defaultMode);
    steps = setupSteps({ reason, defaultMode: modes.defaultMode, setup, claude, words, shown, busy, errors, claudeAppOpened });
    if (shown === null && words !== null) shown = steps.map((step) => step.id);
  } catch (error) {
    view.show({ kind: 'failed', message: error.message });
    return;
  }
  const step = steps[index];
  if (step.id === 'mode') view.show({ kind: 'mode', question });
  else view.show({ kind: 'step', step });
}

// a status that can't be read shows as a failed status, with Try Again
async function claudeStatus() {
  try {
    return parseClaudeStatus(await bridge.request('claudeStatus'));
  } catch (error) {
    return { state: 'failed', version: null, message: error.message, terminal: '', pasteMessage: '' };
  }
}

// asks again every few seconds while Apple's installer runs, until git's state changes; a failed read shows under the git step
function pollWhileInstalling() {
  clearTimeout(poll);
  if (setup.git.state === 'installing' && errors.git === undefined) poll = setTimeout(readSetup, POLL_MS);
}

async function readSetup() {
  try {
    setup = parseSetupReply(await requestSetup());
    claudeAppOpened = false;
  } catch (error) {
    errors.git = error.message;
  }
  show();
  pollWhileInstalling();
}

async function load() {
  clearTimeout(poll);
  view.show({ kind: 'loading' });
  try {
    const [modesData, setupData, status] = await Promise.all([bridge.request('modes'), requestSetup(), claudeStatus()]);
    modes = parseModesReply(modesData);
    setup = parseSetupReply(setupData);
    claude = status;
    claudeAppOpened = false;
  } catch (error) {
    view.show({ kind: 'failed', message: error.message });
    return;
  }
  shown = null;
  index = 0;
  show();
  pollWhileInstalling();
}

// the chosen mode becomes the default, whose words the steps built from its reply speak
async function chooseMode(mode) {
  question = { kind: 'saving' };
  show();
  try {
    modes = parseModesReply(await bridge.request('setDefaultMode', { mode }));
    question = { kind: 'asking' };
  } catch (error) {
    question = { kind: 'failed', message: error.message };
  }
  show();
}

// runs an action with its button disabled; a failure shows under its step
async function run(id, step, body) {
  busy.add(id);
  delete errors[step];
  show();
  try {
    await body();
  } catch (error) {
    errors[step] = error.message;
  }
  busy.delete(id);
  show();
}

async function copy(busyId, step, text) {
  delete errors[step];
  try {
    await bridge.request('copyText', { text });
  } catch (error) {
    errors[step] = error.message;
    show();
    return;
  }
  busy.add(busyId);
  show();
  setTimeout(() => {
    busy.delete(busyId);
    show();
  }, COPIED_MS);
}

// the switch shows its new value while the write is in flight, and its old one after a failure, which shows under the Done step
function setUpdateCheck(on) {
  setup = { ...setup, updates: { ...setup.updates, automatic: on } };
  run('setUpdateCheck', 'done', async () => {
    try {
      setup = parseSetupReply(await bridge.request('setUpdateCheck', { on }));
    } catch (error) {
      setup = { ...setup, updates: { ...setup.updates, automatic: !on } };
      throw error;
    }
  });
}

function stepButton(id) {
  if (id === 'continue' || id === 'skip' || id === 'notNow') {
    index = Math.min(index + 1, shown.length - 1);
    show();
  } else if (id === 'openFolder') {
    run(id, 'done', async () => {
      await bridge.request('openFolder');
      await bridge.request('closeSetup');
    });
  } else if (id === 'close') {
    run(id, 'done', () => bridge.request('closeSetup'));
  }
}

// a Connect that connects moves to Done
function rowAction(id) {
  if (id === 'installGitTools') {
    run(id, 'git', async () => {
      await bridge.request('installGitTools');
      await readSetup();
    });
  } else if (id === 'connect' || id === 'reconnect') {
    run(id, 'claude', async () => {
      const reply = await bridge.request('connectClaude');
      if (reply.cancelled) return;
      claude = parseClaudeStatus(reply.status);
      if (claude.state === 'connected') index = shown.length - 1;
    });
  } else if (id === 'copyMessage') {
    copy(id, 'claude', claude.pasteMessage);
  } else if (id === 'retry') {
    run(id, 'claude', async () => {
      claude = await claudeStatus();
    });
  } else if (id === 'addToClaudeApp') {
    run(id, 'claude', async () => {
      await bridge.request('addToClaudeApp');
      claudeAppOpened = true;
    });
  }
}

document.title = setupWindowTitle(reason);
load();

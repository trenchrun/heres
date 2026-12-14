/** The setup's checks for Settings and the setup assistant: checks the `setup` and `claudeStatus` replies, and builds their rows in a vocabulary. */

import { WORDS, fill } from './words.js';

const GIT_STATES = ['found', 'missing', 'installing'];
const LOCATIONS = ['stable', 'translocated', 'readOnly'];
const CLAUDE_STATES = ['notFound', 'notConnected', 'disabled', 'connected', 'failed'];
// git terms show these commands with a Copy button, each after its lead-in as the row's last paragraph
const HOMEBREW = { lead: "Homebrew's git works too. In a terminal:", text: 'brew install git' };
const TERMINAL_LEAD = 'Or in a terminal:';

/** Checks the `setup` reply; throws naming the first field that isn't as expected. */
export function parseSetupReply(data) {
  const malformed = expecting('parseSetupReply');
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { git, location, helpers } = data;
  if (!isObject(git)) throw malformed('git', 'an object', git);
  if (!GIT_STATES.includes(git.state)) throw malformed('git.state', oneOf(GIT_STATES), git.state);
  if (git.state === 'found' && typeof git.path !== 'string') throw malformed('git.path', 'a string', git.path);
  if (git.state !== 'found' && git.path !== null) throw malformed('git.path', 'null', git.path);
  if (!LOCATIONS.includes(location)) throw malformed('location', oneOf(LOCATIONS), location);
  if (typeof helpers !== 'string') throw malformed('helpers', 'a string', helpers);
  return data;
}

/** Checks the `claudeStatus` reply, or `connectClaude`'s `status`; throws naming the field. */
export function parseClaudeStatus(data) {
  const malformed = expecting('parseClaudeStatus');
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { state, version, message, terminal, pasteMessage } = data;
  if (!CLAUDE_STATES.includes(state)) throw malformed('state', oneOf(CLAUDE_STATES), state);
  const versioned = state === 'disabled' || state === 'connected';
  if (versioned ? typeof version !== 'string' : version !== null) throw malformed('version', versioned ? 'a string' : 'null', version);
  const failed = state === 'failed';
  if (failed ? typeof message !== 'string' : message !== null) throw malformed('message', failed ? 'a string' : 'null', message);
  if (typeof terminal !== 'string') throw malformed('terminal', 'a string', terminal);
  if (typeof pasteMessage !== 'string') throw malformed('pasteMessage', 'a string', pasteMessage);
  return data;
}

/** The Setup rows in a vocabulary: location unless stable, git, then Claude Code; `busy` holds the actions in flight and `command:<row id>` copies. */
export function setupRows({ setup, claude, words, busy = new Set(), errors = {} }) {
  const texts = WORDS[words]?.setup;
  if (texts === undefined) throw new Error(`setupRows: expected words to be gitTerms or plainWords, got ${JSON.stringify(words)}`);
  const context = { texts, gitTerms: words === 'gitTerms', stable: setup.location === 'stable', busy };
  const rows = [...(context.stable ? [] : [locationRow(setup.location, context)]), gitRow(setup.git, context), claudeRow(claude, context)];
  return rows.map((row) => ({ ...row, error: errors[row.id] ?? null }));
}

function locationRow(location, { texts }) {
  return { id: 'location', title: texts.locationTitle, status: texts[location], detail: [texts[`${location}Detail`]], actions: [], command: null };
}

function gitRow(git, context) {
  const { texts, gitTerms } = context;
  const row = { id: 'git', title: texts.gitTitle };
  if (git.state === 'found') return { ...row, status: texts.gitFound, detail: [fill(texts.gitFoundDetail, { path: git.path })], actions: [], command: null };
  if (git.state === 'installing') {
    const actions = [action('installGitTools', texts.openInstallerAgain, context)];
    return { ...row, status: texts.gitInstalling, detail: [texts.gitInstallingDetail], actions, command: null };
  }
  const detail = [texts.gitMissingDetail, ...(gitTerms ? [HOMEBREW.lead] : [])];
  const command = gitTerms ? copyable('git', HOMEBREW.text, context) : null;
  return { ...row, status: texts.gitMissing, detail, actions: [action('installGitTools', texts.installGitTools, context)], command };
}

function claudeRow(claude, context) {
  const { texts, gitTerms, stable } = context;
  const row = { id: 'claude', title: texts.claudeTitle };
  if (claude === null) return { ...row, status: texts.claudeChecking, detail: [], actions: [], command: null };
  if (claude.state === 'failed') {
    return { ...row, status: texts.claudeFailed, detail: [claude.message], actions: [action('retry', texts.retry, context)], command: null };
  }
  if (claude.state === 'notFound') {
    const actions = [action('copyMessage', texts.copyMessage, context)];
    return { ...row, status: texts.claudeNotFound, ...withTerminal([texts.claudeNotFoundDetail], claude, context), actions };
  }
  const connecting = {
    notConnected: ['connect', texts.claudeNotConnected, texts.claudeNotConnectedDetail],
    disabled: ['connect', texts.claudeDisabled, texts.claudeDisabledDetail],
    connected: ['reconnect', texts.claudeConnected, fill(texts.claudeConnectedDetail, { version: claude.version })],
  };
  const [id, status, text] = connecting[claude.state];
  const detail = [text, ...(stable ? [] : [texts.needsStableLocation])];
  const actions = [action(id, texts[id], context, stable)];
  if (claude.state === 'notConnected' && gitTerms) return { ...row, status, ...withTerminal(detail, claude, context), actions };
  return { ...row, status, detail, actions, command: null };
}

// git terms end the row with the terminal command and its lead-in
function withTerminal(detail, claude, context) {
  if (!context.gitTerms) return { detail, command: null };
  return { detail: [...detail, TERMINAL_LEAD], command: copyable('claude', claude.terminal, context) };
}

function action(id, label, { texts, busy }, enabled = true) {
  if (!busy.has(id)) return { id, label, enabled };
  const busyLabels = { installGitTools: texts.installing, connect: texts.connecting, reconnect: texts.connecting, copyMessage: texts.copied };
  return { id, label: busyLabels[id] ?? label, enabled: false };
}

function copyable(rowId, text, { texts, busy }) {
  return { text, label: busy.has(`command:${rowId}`) ? texts.copied : texts.copy };
}

function oneOf(values) {
  return `${values.slice(0, -1).join(', ')} or ${values.at(-1)}`;
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function expecting(parser) {
  return (field, expected, value) => new Error(`${parser}: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}

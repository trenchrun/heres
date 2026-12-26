/** The setup's checks for Settings and the setup assistant: checks the `setup` and `claudeStatus` replies, and builds the rows and steps in a vocabulary. */

import { QUESTION } from './modes-model.js';
import { WORDS, fill } from './words.js';

const GIT_STATES = ['found', 'missing', 'installing'];
const LOCATIONS = ['stable', 'translocated', 'readOnly'];
const CLAUDE_STATES = ['notFound', 'notConnected', 'disabled', 'connected', 'failed'];
const ELIGIBILITIES = ['canInstall', 'homebrew', 'unsigned', 'translocated', 'readOnly', 'notWritable'];
const CLAUDE_APP_STATES = ['notInstalled', 'elsewhere', 'ready'];
const BREW_UPGRADE = 'brew upgrade heres';
// git terms show these commands with a Copy button, each after its lead-in as the row's last paragraph
const HOMEBREW = { lead: "Homebrew's git works too. In a terminal:", text: 'brew install git' };
const TERMINAL_LEAD = 'Or in a terminal:';
const LINK_LEAD = 'To use the heres command in a terminal, link it into ~/.local/bin:';
const REASONS = ['first', 'mode', 'git', 'menu'];
const WINDOW_TITLES = { first: 'Welcome to Heres', other: 'Set Up Heres' };

/** Checks the `setup` reply; throws naming the first field that isn't as expected. */
export function parseSetupReply(data) {
  const malformed = expecting('parseSetupReply');
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { git, location, helpers, updates, claudeApp, cloud } = data;
  if (!isObject(git)) throw malformed('git', 'an object', git);
  if (!GIT_STATES.includes(git.state)) throw malformed('git.state', oneOf(GIT_STATES), git.state);
  if (git.state === 'found' && typeof git.path !== 'string') throw malformed('git.path', 'a string', git.path);
  if (git.state !== 'found' && git.path !== null) throw malformed('git.path', 'null', git.path);
  if (!LOCATIONS.includes(location)) throw malformed('location', oneOf(LOCATIONS), location);
  if (typeof helpers !== 'string') throw malformed('helpers', 'a string', helpers);
  if (!isObject(updates)) throw malformed('updates', 'an object', updates);
  if (typeof updates.automatic !== 'boolean') throw malformed('updates.automatic', 'a boolean', updates.automatic);
  if (typeof updates.version !== 'string') throw malformed('updates.version', 'a string', updates.version);
  if (!ELIGIBILITIES.includes(updates.eligibility)) throw malformed('updates.eligibility', oneOf(ELIGIBILITIES), updates.eligibility);
  if (!isObject(claudeApp)) throw malformed('claudeApp', 'an object', claudeApp);
  if (!CLAUDE_APP_STATES.includes(claudeApp.state)) throw malformed('claudeApp.state', oneOf(CLAUDE_APP_STATES), claudeApp.state);
  if (!isObject(cloud)) throw malformed('cloud', 'an object', cloud);
  if (typeof cloud.message !== 'string') throw malformed('cloud.message', 'a string', cloud.message);
  if (!Number.isInteger(cloud.tokens) || cloud.tokens < 1) throw malformed('cloud.tokens', 'a positive whole number', cloud.tokens);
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

/** The Setup rows in a vocabulary; `busy` holds the actions and `command:<row id>` copies in flight, and `claudeAppOpened` that Add to Claude App… ran. */
export function setupRows({ setup, claude, words, busy = new Set(), errors = {}, claudeAppOpened = false }) {
  const texts = WORDS[words]?.setup;
  if (texts === undefined) throw new Error(`setupRows: expected words to be gitTerms or plainWords, got ${JSON.stringify(words)}`);
  const context = { texts, gitTerms: words === 'gitTerms', stable: setup.location === 'stable', busy };
  const rows = [
    ...(context.stable ? [] : [locationRow(setup.location, context)]),
    gitRow(setup.git, context),
    claudeRow(claude, context),
    claudeAppRow(setup.claudeApp, claudeAppOpened, context),
    cloudRow(setup.cloud, context),
    updatesRow(setup.updates, context),
  ];
  return rows.map((row) => ({ toggle: null, ...row, error: errors[row.id] ?? null }));
}

/** The assistant's steps for why it opened and what the setup holds, or the mode step alone without words; `shown` keeps a first build's steps. */
export function setupSteps({ reason, defaultMode, setup, claude, words, shown = null, busy = new Set(), errors = {}, claudeAppOpened = false }) {
  if (!REASONS.includes(reason)) throw new Error(`setupSteps: expected reason to be ${oneOf(REASONS)}, got ${JSON.stringify(reason)}`);
  if (defaultMode === null && words === null) return [modeStep(errors)];
  const texts = WORDS[words]?.setup;
  if (texts === undefined) throw new Error(`setupSteps: expected words to be gitTerms or plainWords, got ${JSON.stringify(words)}`);
  const ids = shown ?? [
    ...(defaultMode === null ? ['mode'] : []),
    ...(setup.location === 'stable' ? [] : ['location']),
    ...(setup.git.state === 'found' ? [] : ['git']),
    ...(reason === 'git' ? [] : ['claude']),
    'done',
  ];
  const rows = Object.fromEntries(setupRows({ setup, claude, words, busy, claudeAppOpened }).map((row) => [row.id, row]));
  const context = { texts, gitTerms: words === 'gitTerms', busy };
  const builders = {
    mode: () => modeStep(errors),
    location: () => locationStep(rows.location, context),
    git: () => gitStep(rows.git, setup.git, context),
    claude: () => claudeStep(rows.claude, rows.claudeApp, claude, context),
    done: () => doneStep(setup, context),
  };
  return ids.map((id) => ({ ...builders[id](), error: errors[id] ?? null }));
}

/** The assistant window's title for why it opened. */
export function setupWindowTitle(reason) {
  return reason === 'first' ? WINDOW_TITLES.first : WINDOW_TITLES.other;
}

// the mode question shows its own heading, choices and texts
function modeStep(errors) {
  return { id: 'mode', title: QUESTION.heading, content: [], buttons: [], error: errors.mode ?? null };
}

// a place that stays again leaves the location row out
function locationStep(row, { texts, busy }) {
  const content = [text(texts.locationStepDetail), ...(row === undefined ? [] : [rowBlock(row)])];
  return { id: 'location', title: texts.locationTitle, content, buttons: [stepButton('continue', texts.continue, { busy, primary: true })] };
}

function gitStep(row, git, { texts, busy }) {
  const found = git.state === 'found';
  const skip = found ? [] : [stepButton('skip', texts.skipForNow, { busy })];
  const buttons = [...skip, stepButton('continue', texts.continue, { busy, enabled: found, primary: true })];
  return { id: 'git', title: row.title, content: [rowBlock(row)], buttons };
}

// without a claude command there is nothing to connect, so Continue follows Copy Commands; the location step came before, not above
function claudeStep(row, appRow, claude, { texts, busy }) {
  const connected = claude?.state === 'connected';
  const enabled = connected || claude?.state === 'notFound';
  const notNow = connected ? [] : [stepButton('notNow', texts.notNow, { busy })];
  const buttons = [...notNow, stepButton('continue', texts.continue, { busy, enabled, primary: true })];
  const detail = row.detail.map((paragraph) => (paragraph === texts.needsStableLocation ? texts.needsStableLocationStep : paragraph));
  return { id: 'claude', title: row.title, content: [rowBlock({ ...row, detail }), rowBlock(appRow)], buttons };
}

function doneStep(setup, { texts, gitTerms, busy }) {
  const link = `ln -s ${shellWord(`${setup.helpers}/heres`)} ~/.local/bin/heres`;
  const command = { kind: 'command', id: 'done', text: link, label: busy.has('command:done') ? texts.copied : texts.copy };
  const updates = setup.updates.eligibility === 'canInstall' ? [{ kind: 'toggle', ...updateSwitch(setup.updates, { texts, busy }) }] : [];
  const content = [
    text(texts.doneDetail),
    ...(gitTerms ? [text(LINK_LEAD), command] : []),
    ...(updates.length > 0 ? [...updates, text(texts.updatesAutomaticDetail)] : []),
    text(texts.doneSettings),
    ...(setup.git.state === 'found' ? [] : [{ kind: 'note', text: texts.doneNoGit }]),
  ];
  const buttons = [stepButton('close', texts.close, { busy }), stepButton('openFolder', texts.openFolder, { busy, primary: true })];
  return { id: 'done', title: texts.doneTitle, content, buttons };
}

function text(value) {
  return { kind: 'text', text: value };
}

function rowBlock(row) {
  return { kind: 'row', row };
}

function stepButton(id, label, { busy, enabled = true, primary = false }) {
  return { id, label, enabled: enabled && !busy.has(id), primary };
}

// a path the shell would split or expand goes in single quotes
function shellWord(value) {
  return /^[\w@%+=:,./-]+$/.test(value) ? value : `'${value.replaceAll("'", "'\\''")}'`;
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

function claudeAppRow(claudeApp, opened, context) {
  const { texts } = context;
  const row = { id: 'claudeApp', title: texts.claudeAppTitle, command: null };
  if (claudeApp.state === 'notInstalled') return { ...row, status: texts.claudeAppNotInstalled, detail: [texts.claudeAppNotInstalledDetail], actions: [] };
  if (claudeApp.state === 'elsewhere') return { ...row, status: texts.claudeAppElsewhere, detail: [texts.claudeAppElsewhereDetail], actions: [] };
  const detail = [texts.claudeAppReadyDetail, ...(opened ? [texts.claudeAppOpened] : [])];
  return { ...row, status: texts.claudeAppReady, detail, actions: [action('addToClaudeApp', texts.addToClaudeApp, context)] };
}

// Heres can't see whether a repository has the section, so the row has no status
function cloudRow(cloud, context) {
  const { texts } = context;
  const detail = [texts.cloudDetail, fill(texts.cloudCost, { tokens: cloud.tokens })];
  return { id: 'cloud', title: texts.cloudTitle, status: null, detail, actions: [action('copyCloudSetup', texts.copyCloudSetup, context)], command: null };
}

// only a copy that can install itself checks automatically, so only it shows the switch
function updatesRow(updates, context) {
  const { texts } = context;
  const row = { id: 'updates', title: texts.updatesTitle, status: fill(texts.updatesVersion, { version: updates.version }) };
  const actions = [action('checkForUpdates', texts.checkNow, context)];
  if (updates.eligibility === 'canInstall') {
    return { ...row, detail: [texts.updatesAutomaticDetail], toggle: updateSwitch(updates, context), actions, command: null };
  }
  if (updates.eligibility === 'homebrew') return { ...row, detail: [texts.updatesHomebrew], actions, command: copyable('updates', BREW_UPGRADE, context) };
  const reasons = {
    unsigned: texts.updatesUnsigned,
    translocated: texts.updatesLocation,
    readOnly: texts.updatesLocation,
    notWritable: texts.updatesNotWritable,
  };
  return { ...row, detail: [reasons[updates.eligibility]], actions, command: null };
}

function updateSwitch(updates, { texts, busy }) {
  return { id: 'updates', label: texts.updatesAutomatic, on: updates.automatic, enabled: !busy.has('setUpdateCheck') };
}

// git terms end the row with the terminal command and its lead-in
function withTerminal(detail, claude, context) {
  if (!context.gitTerms) return { detail, command: null };
  return { detail: [...detail, TERMINAL_LEAD], command: copyable('claude', claude.terminal, context) };
}

function action(id, label, { texts, busy }, enabled = true) {
  if (!busy.has(id)) return { id, label, enabled };
  const busyLabels = {
    installGitTools: texts.installing,
    connect: texts.connecting,
    reconnect: texts.connecting,
    copyMessage: texts.copied,
    copyCloudSetup: texts.copied,
    addToClaudeApp: texts.openingClaude,
  };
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

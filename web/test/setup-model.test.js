import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseClaudeStatus, parseSetupReply, setupRows } from '../js/setup-model.js';

const HELPERS = '/Applications/Heres.app/Contents/Helpers';
const TERMINAL = 'claude plugin install heres --marketplace trenchrun/heres';
const PASTE = 'Please connect Claude Code to Heres.';

function setupReply({ git = 'found', location = 'stable' } = {}) {
  return { git: { state: git, path: git === 'found' ? '/usr/bin/git' : null }, location, helpers: HELPERS };
}

function claudeReply(state = 'notConnected', { version = null, message = null } = {}) {
  return { state, version, message, terminal: TERMINAL, pasteMessage: PASTE };
}

const connected = claudeReply('connected', { version: '0.3.1' });

function rows({ setup = setupReply(), claude = claudeReply(), words = 'gitTerms', busy = new Set(), errors = {} } = {}) {
  return setupRows({ setup, claude, words, busy, errors });
}

function row(id, options) {
  return rows(options).find((candidate) => candidate.id === id);
}

test('parseSetupReply accepts each git state and location', () => {
  for (const git of ['found', 'missing', 'installing']) {
    for (const location of ['stable', 'translocated', 'readOnly']) {
      assert.deepEqual(parseSetupReply(setupReply({ git, location })), setupReply({ git, location }));
    }
  }
});

const malformedSetup = [
  ['a reply that isn\'t an object', () => [], /parseSetupReply: expected the reply to be an object/],
  ['git that isn\'t an object', (data) => ({ ...data, git: 'found' }), /expected git to be an object/],
  [
    'an unknown git state',
    (data) => ({ ...data, git: { state: 'broken', path: null } }),
    /expected git.state to be found, missing or installing, got "broken"/,
  ],
  ['found git without a path', (data) => ({ ...data, git: { state: 'found', path: null } }), /expected git.path to be a string, got null/],
  ['missing git with a path', (data) => ({ ...data, git: { state: 'missing', path: '/usr/bin/git' } }), /expected git.path to be null, got "\/usr\/bin\/git"/],
  ['an unknown location', (data) => ({ ...data, location: 'moved' }), /expected location to be stable, translocated or readOnly, got "moved"/],
  ['helpers that isn\'t a string', (data) => ({ ...data, helpers: null }), /expected helpers to be a string, got null/],
];

for (const [name, change, error] of malformedSetup) {
  test(`parseSetupReply names the field of ${name}`, () => {
    assert.throws(() => parseSetupReply(change(setupReply())), error);
  });
}

test('parseClaudeStatus accepts each state', () => {
  const replies = [
    claudeReply('notFound'),
    claudeReply('notConnected'),
    claudeReply('disabled', { version: '0.3.1' }),
    connected,
    claudeReply('failed', { message: 'claude: settings.json is invalid' }),
  ];

  assert.deepEqual(replies.map(parseClaudeStatus), replies);
});

const malformedClaude = [
  ['a reply that isn\'t an object', () => null, /parseClaudeStatus: expected the reply to be an object, got null/],
  ['an unknown state', (data) => ({ ...data, state: 'gone' }), /expected state to be notFound, notConnected, disabled, connected or failed, got "gone"/],
  ['connected without a version', () => claudeReply('connected'), /expected version to be a string, got null/],
  ['not connected with a version', () => claudeReply('notConnected', { version: '0.3.1' }), /expected version to be null, got "0.3.1"/],
  ['failed without a message', () => claudeReply('failed'), /expected message to be a string, got null/],
  ['not found with a message', () => claudeReply('notFound', { message: 'x' }), /expected message to be null, got "x"/],
  ['terminal that isn\'t a string', (data) => ({ ...data, terminal: 1 }), /expected terminal to be a string, got 1/],
  ['pasteMessage that isn\'t a string', (data) => ({ ...data, pasteMessage: undefined }), /expected pasteMessage to be a string, got undefined/],
];

for (const [name, change, error] of malformedClaude) {
  test(`parseClaudeStatus names the field of ${name}`, () => {
    assert.throws(() => parseClaudeStatus(change(claudeReply())), error);
  });
}

test('the rows are git then Claude Code where Heres runs from a place that stays', () => {
  assert.deepEqual(rows().map((candidate) => [candidate.id, candidate.title]), [['git', 'Git'], ['claude', 'Claude Code']]);
});

test('a translocated or read-only Heres adds the location row first, saying to move it to Applications', () => {
  for (const location of ['translocated', 'readOnly']) {
    const [first] = rows({ setup: setupReply({ location }) });

    assert.equal(first.id, 'location', location);
    assert.equal(first.title, 'Where Heres runs from');
    assert.match(first.detail.join(' '), /Quit Heres, drag it to Applications and open it from there\./);
    assert.deepEqual([first.actions, first.command], [[], null]);
  }
});

test('the location row names the temporary copy or the disk image', () => {
  const statuses = ['translocated', 'readOnly'].map((location) => rows({ setup: setupReply({ location }) })[0].status);

  assert.deepEqual(statuses, ['A temporary copy', 'The disk image']);
});

test('found git shows Installed and its path in git terms, and Ready in plain words', () => {
  const git = row('git');
  const plain = row('git', { words: 'plainWords' });

  assert.deepEqual([git.status, git.detail, git.actions, git.command], ['Installed', ['/usr/bin/git'], [], null]);
  assert.deepEqual([plain.title, plain.status, plain.actions, plain.command], ['Folder history', 'Ready', [], null]);
  assert.doesNotMatch(plain.detail.join(' '), /\/usr\/bin\/git/);
});

test('missing git offers the Command Line Tools in git terms, with Homebrew\'s command to copy', () => {
  const git = row('git', { setup: setupReply({ git: 'missing' }) });

  assert.equal(git.status, 'Not installed');
  assert.match(git.detail.join(' '), /Command Line Developer Tools/);
  assert.match(git.detail.at(-1), /Homebrew/);
  assert.deepEqual(git.actions, [{ id: 'installGitTools', label: 'Install Command Line Tools…', enabled: true }]);
  assert.deepEqual(git.command, { text: 'brew install git', label: 'Copy' });
});

test('missing git offers Apple\'s free download in plain words, without a command', () => {
  const git = row('git', { setup: setupReply({ git: 'missing' }), words: 'plainWords' });

  assert.match(git.detail.join(' '), /free download from Apple/);
  assert.doesNotMatch(git.detail.join(' '), /Homebrew/);
  assert.deepEqual(git.actions, [{ id: 'installGitTools', label: 'Install…', enabled: true }]);
  assert.equal(git.command, null);
});

test('installing git waits for Apple\'s installer and offers to open it again, in both vocabularies', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const git = row('git', { setup: setupReply({ git: 'installing' }), words });

    assert.equal(git.status, 'Waiting for Apple\'s installer', words);
    assert.match(git.detail.join(' '), /click Install and agree to the license/, words);
    assert.deepEqual(git.actions, [{ id: 'installGitTools', label: 'Open Installer Again', enabled: true }], words);
    assert.equal(git.command, null, words);
  }
});

test('Claude Code not found offers Copy Commands, with the terminal command only in git terms', () => {
  const claude = row('claude', { claude: claudeReply('notFound') });
  const plain = row('claude', { claude: claudeReply('notFound'), words: 'plainWords' });

  assert.deepEqual([claude.status, claude.actions], ['Not found', [{ id: 'copyMessage', label: 'Copy Commands', enabled: true }]]);
  assert.deepEqual(claude.command, { text: TERMINAL, label: 'Copy' });
  assert.deepEqual([plain.title, plain.actions.map((action) => action.id), plain.command], ['Claude', ['copyMessage'], null]);
});

test('Claude Code not connected offers Connect…, with the terminal command only in git terms', () => {
  const claude = row('claude');
  const plain = row('claude', { words: 'plainWords' });

  assert.deepEqual([claude.status, claude.actions], ['Not connected', [{ id: 'connect', label: 'Connect…', enabled: true }]]);
  assert.deepEqual(claude.command, { text: TERMINAL, label: 'Copy' });
  assert.match(plain.detail.join(' '), /lets Claude read your comments and show what it's doing in Heres/);
  assert.deepEqual([plain.actions, plain.command], [[{ id: 'connect', label: 'Connect…', enabled: true }], null]);
});

test('a disabled plugin offers Connect…, which turns it on', () => {
  const claude = row('claude', { claude: claudeReply('disabled', { version: '0.3.1' }) });
  const plain = row('claude', { claude: claudeReply('disabled', { version: '0.3.1' }), words: 'plainWords' });

  assert.deepEqual([claude.status, claude.actions.map((action) => action.id), claude.command], ['Disabled', ['connect'], null]);
  assert.deepEqual([plain.status, plain.actions.map((action) => action.id)], ['Turned off', ['connect']]);
});

test('a connected plugin shows Connected and Reconnect…, with the version only in git terms', () => {
  const claude = row('claude', { claude: connected });
  const plain = row('claude', { claude: connected, words: 'plainWords' });

  assert.deepEqual([claude.status, claude.actions, claude.command], ['Connected', [{ id: 'reconnect', label: 'Reconnect…', enabled: true }], null]);
  assert.match(claude.detail.join(' '), /0\.3\.1/);
  assert.equal(plain.status, 'Connected');
  assert.doesNotMatch(plain.detail.join(' '), /0\.3\.1/);
});

test('a failed status shows Claude Code\'s message and Try Again', () => {
  const claude = row('claude', { claude: claudeReply('failed', { message: 'claude: settings.json is invalid' }) });

  assert.deepEqual(
    [claude.status, claude.detail, claude.actions, claude.command],
    ['Couldn\'t check', ['claude: settings.json is invalid'], [{ id: 'retry', label: 'Try Again', enabled: true }], null],
  );
});

test('a status still loading shows Checking… without actions', () => {
  const claude = row('claude', { claude: null });

  assert.deepEqual([claude.status, claude.detail, claude.actions, claude.command], ['Checking…', [], [], null]);
});

test('away from a place that stays, Connect… and Reconnect… are disabled and point to the location row', () => {
  for (const status of [claudeReply(), claudeReply('disabled', { version: '0.3.1' }), connected]) {
    const claude = row('claude', { setup: setupReply({ location: 'translocated' }), claude: status });

    assert.deepEqual(claude.actions.map((action) => action.enabled), [false], status.state);
    assert.match(claude.detail.join(' '), /see Where Heres runs from, above/, status.state);
  }
});

test('away from a place that stays, Copy Commands and Try Again stay enabled', () => {
  const setup = setupReply({ location: 'readOnly' });
  const states = [claudeReply('notFound'), claudeReply('failed', { message: 'x' })];

  assert.deepEqual(states.map((status) => row('claude', { setup, claude: status }).actions[0].enabled), [true, true]);
});

test('an action in flight is disabled and says what it does', () => {
  const cases = [
    [{ setup: setupReply({ git: 'missing' }), busy: new Set(['installGitTools']) }, 'git', 'Installing…'],
    [{ busy: new Set(['connect']) }, 'claude', 'Connecting…'],
    [{ claude: connected, busy: new Set(['reconnect']) }, 'claude', 'Connecting…'],
    [{ claude: claudeReply('notFound'), busy: new Set(['copyMessage']) }, 'claude', 'Copied'],
    [{ claude: claudeReply('failed', { message: 'x' }), busy: new Set(['retry']) }, 'claude', 'Try Again'],
  ];

  for (const [options, id, label] of cases) assert.deepEqual(row(id, options).actions, [{ id: row(id, options).actions[0].id, label, enabled: false }]);
});

test('a command\'s Copy says Copied while its row\'s copy is in flight, and only its row\'s', () => {
  const busy = new Set(['command:claude']);
  const [git, claude] = rows({ setup: setupReply({ git: 'missing' }), busy });

  assert.deepEqual([git.command.label, claude.command.label], ['Copy', 'Copied']);
});

test('a failed action\'s message shows under its row, and no other', () => {
  const [git, claude] = rows({ errors: { claude: 'Claude Code wasn\'t found.' } });

  assert.deepEqual([git.error, claude.error], [null, 'Claude Code wasn\'t found.']);
});

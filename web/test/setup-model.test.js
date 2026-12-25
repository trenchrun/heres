import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseClaudeStatus, parseSetupReply, setupRows, setupSteps, setupWindowTitle } from '../js/setup-model.js';

const HELPERS = '/Applications/Heres.app/Contents/Helpers';
const TERMINAL = 'claude plugin install heres --marketplace trenchrun/heres';
const PASTE = 'Please connect Claude Code to Heres.';
const CLOUD = { message: 'Add the section below to CLAUDE.md.', tokens: 150 };

function setupReply({ git = 'found', location = 'stable', eligibility = 'canInstall', automatic = true, claudeApp = 'ready' } = {}) {
  const updates = { automatic, version: '1.0.0', eligibility };
  const path = git === 'found' ? '/usr/bin/git' : null;
  return { git: { state: git, path }, location, helpers: HELPERS, updates, claudeApp: { state: claudeApp }, cloud: CLOUD };
}

const CLAUDE_APP_STATES = ['notInstalled', 'elsewhere', 'ready'];

const ELIGIBILITIES = ['canInstall', 'homebrew', 'unsigned', 'translocated', 'readOnly', 'notWritable'];

function claudeReply(state = 'notConnected', { version = null, message = null } = {}) {
  return { state, version, message, terminal: TERMINAL, pasteMessage: PASTE };
}

const connected = claudeReply('connected', { version: '0.3.1' });

function rows({ setup = setupReply(), claude = claudeReply(), words = 'gitTerms', busy = new Set(), errors = {}, claudeAppOpened } = {}) {
  return setupRows({ setup, claude, words, busy, errors, claudeAppOpened });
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

test('parseSetupReply accepts each update eligibility and either switch', () => {
  for (const eligibility of ELIGIBILITIES) {
    for (const automatic of [true, false]) assert.deepEqual(parseSetupReply(setupReply({ eligibility, automatic })), setupReply({ eligibility, automatic }));
  }
});

malformedSetup.push(
  ['a reply without updates', ({ updates, ...data }) => data, /parseSetupReply: expected updates to be an object, got undefined/],
  [
    'a switch that isn\'t a boolean',
    (data) => ({ ...data, updates: { ...data.updates, automatic: 'on' } }),
    /expected updates.automatic to be a boolean, got "on"/,
  ],
  ['a version that isn\'t a string', (data) => ({ ...data, updates: { ...data.updates, version: 1 } }), /expected updates.version to be a string, got 1/],
  [
    'an unknown eligibility',
    (data) => ({ ...data, updates: { ...data.updates, eligibility: 'stable' } }),
    /expected updates.eligibility to be canInstall, homebrew, unsigned, translocated, readOnly or notWritable, got "stable"/,
  ],
);

test('parseSetupReply accepts each Claude app state', () => {
  for (const claudeApp of CLAUDE_APP_STATES) assert.deepEqual(parseSetupReply(setupReply({ claudeApp })), setupReply({ claudeApp }));
});

malformedSetup.push(
  ['a reply without claudeApp', ({ claudeApp, ...data }) => data, /parseSetupReply: expected claudeApp to be an object, got undefined/],
  [
    'an unknown Claude app state',
    (data) => ({ ...data, claudeApp: { state: 'installed' } }),
    /expected claudeApp.state to be notInstalled, elsewhere or ready, got "installed"/,
  ],
);

malformedSetup.push(
  ['a reply without cloud', ({ cloud, ...data }) => data, /parseSetupReply: expected cloud to be an object, got undefined/],
  ['a cloud message that isn\'t a string', (data) => ({ ...data, cloud: { ...CLOUD, message: null } }), /expected cloud.message to be a string, got null/],
  [
    'a cloud cost that isn\'t a whole number',
    (data) => ({ ...data, cloud: { ...CLOUD, tokens: 1.5 } }),
    /expected cloud.tokens to be a positive whole number, got 1.5/,
  ],
);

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

test('the rows are git, Claude Code, the Claude app, Claude in the cloud then Updates where Heres runs from a place that stays', () => {
  assert.deepEqual(rows().map((candidate) => [candidate.id, candidate.title]), [
    ['git', 'Git'],
    ['claude', 'Claude Code'],
    ['claudeApp', 'Claude app'],
    ['cloud', 'Claude in the cloud'],
    ['updates', 'Updates'],
  ]);
  const plain = rows({ words: 'plainWords' }).map((candidate) => candidate.title);
  assert.deepEqual(plain, ['Folder history', 'Claude', 'Claude app', 'Claude in the cloud', 'Updates']);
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

test('the Claude app row says to install the Claude app when it isn\'t, without an action, in both vocabularies', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const app = row('claudeApp', { setup: setupReply({ claudeApp: 'notInstalled' }), words });

    assert.deepEqual(
      [app.title, app.status, app.detail, app.actions, app.command],
      ['Claude app', 'Not installed', ['Install the Claude app to use Heres in its chat.'], [], null],
      words,
    );
  }
});

test('the Claude app row says to move Heres to Applications when it runs elsewhere, without an action, in both vocabularies', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const app = row('claudeApp', { setup: setupReply({ claudeApp: 'elsewhere' }), words });

    assert.deepEqual(
      [app.status, app.detail, app.actions, app.command],
      ['Not available', ['Move Heres to your Applications folder to add it to the Claude app.'], [], null],
      words,
    );
  }
});

test('the Claude app row offers Add to Claude App… when ready, saying what it adds in each vocabulary', () => {
  const app = row('claudeApp');
  const plain = row('claudeApp', { words: 'plainWords' });

  assert.deepEqual([app.status, plain.status], ['Available', 'Available']);
  assert.deepEqual(app.detail, [
    'Adds Heres\' MCP tools to the Claude app\'s chat, which reads your review when you tell it “Check my Heres comments”. Claude asks before adding it.',
  ]);
  assert.deepEqual(plain.detail, [
    'Lets Claude in the Claude app read your comments when you tell it “Check my Heres comments”. Claude asks before adding Heres.',
  ]);
  for (const candidate of [app, plain]) {
    assert.deepEqual([candidate.actions, candidate.command], [[{ id: 'addToClaudeApp', label: 'Add to Claude App…', enabled: true }], null]);
  }
});

test('after Add to Claude App… opens Claude, the row says to finish in Claude\'s window', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const app = row('claudeApp', { words, claudeAppOpened: true });

    assert.equal(app.detail.length, 2, words);
    assert.equal(app.detail[1], 'Finish in Claude\'s window.', words);
  }
});

test('Add to Claude App… is disabled and says it opens Claude while it runs, and its failure shows under its row', () => {
  const [, , app] = rows({ busy: new Set(['addToClaudeApp']), errors: { claudeApp: 'The Claude app isn\'t installed.' } });

  assert.deepEqual(app.actions, [{ id: 'addToClaudeApp', label: 'Opening Claude…', enabled: false }]);
  assert.equal(app.error, 'The Claude app isn\'t installed.');
});

test('the cloud row says where to paste the message, when it works and what it costs, in each vocabulary', () => {
  const cloud = row('cloud');
  const plain = row('cloud', { words: 'plainWords' });

  assert.deepEqual(cloud.detail, [
    'Paste this message into a cloud session, once per repository, to add a section to its CLAUDE.md. New sessions follow it once that branch is merged.',
    'Costs about 150 tokens in every Claude Code session in that repository, for everyone who uses it.',
  ]);
  assert.deepEqual(plain.detail, [
    'Paste this message into a cloud session, once per folder. Claude then saves a version after each task there, described in plain words. '
      + 'It works for new sessions once that draft is combined into the main version.',
    'Costs about 150 tokens in every Claude Code session in that folder, for everyone who uses it.',
  ]);
  for (const candidate of [cloud, plain]) {
    assert.deepEqual([candidate.title, candidate.status, candidate.command], ['Claude in the cloud', null, null]);
    assert.deepEqual(candidate.actions, [{ id: 'copyCloudSetup', label: 'Copy Setup Message', enabled: true }]);
  }
});

test('the cloud row\'s cost follows the reply\'s tokens', () => {
  const setup = { ...setupReply(), cloud: { ...CLOUD, tokens: 175 } };

  assert.match(row('cloud', { setup }).detail[1], /^Costs about 175 tokens /);
});

test('Copy Setup Message says Copied while its copy is in flight, and a failed copy shows under its row alone', () => {
  const copying = row('cloud', { busy: new Set(['copyCloudSetup']) });
  const failed = rows({ errors: { cloud: 'The message couldn\'t be copied.' } });

  assert.deepEqual(copying.actions, [{ id: 'copyCloudSetup', label: 'Copied', enabled: false }]);
  assert.deepEqual(failed.filter((candidate) => candidate.error !== null).map((candidate) => [candidate.id, candidate.error]), [
    ['cloud', 'The message couldn\'t be copied.'],
  ]);
});

test('Updates where Heres can install shows the version, the switch, what it contacts and Check Now', () => {
  const updates = row('updates');

  assert.equal(updates.status, 'Heres 1.0.0');
  assert.deepEqual(updates.toggle, { id: 'updates', label: 'Check for updates automatically', on: true, enabled: true });
  assert.deepEqual(updates.detail, ['Once a day, Heres checks GitHub Releases for a newer version.']);
  assert.deepEqual([updates.actions, updates.command], [[{ id: 'checkForUpdates', label: 'Check Now', enabled: true }], null]);
  assert.equal(row('updates', { setup: setupReply({ automatic: false }) }).toggle.on, false);
});

test('Updates in plain words asks GitHub whether a new version is out', () => {
  const updates = row('updates', { words: 'plainWords' });

  assert.deepEqual([updates.status, updates.toggle.label], ['Heres 1.0.0', 'Check for updates automatically']);
  assert.deepEqual(updates.detail, ['Once a day, Heres asks GitHub whether a new version is out.']);
});

test('Updates where Heres can\'t install shows the version, why, and Check Now, without the switch, in both vocabularies', () => {
  const reasons = {
    homebrew: /^Homebrew updates Heres:$/,
    unsigned: /isn't signed with a Developer ID, so it doesn't update itself\.$/,
    translocated: /^Heres updates itself once it's in .*Applications/,
    readOnly: /^Heres updates itself once it's in .*Applications/,
    notWritable: /^Heres can't update itself: you can't change the folder it's in\.$/,
  };
  for (const words of ['gitTerms', 'plainWords']) {
    for (const [eligibility, reason] of Object.entries(reasons)) {
      const updates = row('updates', { setup: setupReply({ eligibility }), words });

      assert.equal(updates.status, 'Heres 1.0.0', eligibility);
      assert.equal(updates.toggle, null, eligibility);
      assert.equal(updates.detail.length, 1, eligibility);
      assert.match(updates.detail[0], reason, `${words} ${eligibility}`);
      assert.deepEqual(updates.actions.map((action) => action.id), ['checkForUpdates'], eligibility);
    }
  }
});

test('a Homebrew install shows brew upgrade heres with Copy, and only it has a command', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    assert.deepEqual(row('updates', { setup: setupReply({ eligibility: 'homebrew' }), words }).command, { text: 'brew upgrade heres', label: 'Copy' }, words);
  }
  const busy = new Set(['command:updates']);
  assert.equal(row('updates', { setup: setupReply({ eligibility: 'homebrew' }), busy }).command.label, 'Copied');
  for (const eligibility of ['canInstall', 'unsigned', 'translocated', 'readOnly', 'notWritable']) {
    assert.equal(row('updates', { setup: setupReply({ eligibility }) }).command, null, eligibility);
  }
});

test('the update switch is disabled while its write is in flight, and Check Now while it runs; a failed write shows under the row', () => {
  const writing = row('updates', { busy: new Set(['setUpdateCheck']) });
  const checking = row('updates', { busy: new Set(['checkForUpdates']) });
  const failed = rows({ errors: { updates: 'The switch couldn\'t be saved.' } });

  assert.deepEqual([writing.toggle.enabled, writing.actions[0].enabled], [false, true]);
  assert.deepEqual([checking.toggle.enabled, checking.actions[0]], [true, { id: 'checkForUpdates', label: 'Check Now', enabled: false }]);
  assert.deepEqual(failed.map((candidate) => candidate.error), [null, null, null, null, 'The switch couldn\'t be saved.']);
});

test('the rows other than Updates have no switch', () => {
  const all = rows({ setup: setupReply({ git: 'missing', location: 'translocated' }) });

  assert.deepEqual(all.map((candidate) => [candidate.id, candidate.toggle]), [
    ['location', null],
    ['git', null],
    ['claude', null],
    ['claudeApp', null],
    ['cloud', null],
    ['updates', all[5].toggle],
  ]);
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

function steps({
  reason = 'first',
  defaultMode = 'engineering',
  setup = setupReply(),
  claude = claudeReply(),
  words = 'gitTerms',
  shown,
  busy,
  errors,
  claudeAppOpened,
} = {}) {
  return setupSteps({ reason, defaultMode, setup, claude, words, shown, busy, errors, claudeAppOpened });
}

function step(id, options) {
  return steps(options).find((candidate) => candidate.id === id);
}

const ids = (list) => list.map((candidate) => candidate.id);
const buttons = (candidate) => candidate.buttons.map(({ id, enabled }) => [id, enabled]);
const texts = (candidate) => candidate.content.filter((block) => block.kind === 'text' || block.kind === 'note').map((block) => block.text).join(' ');

test('a first launch or a mode choice asks for the mode, then Claude Code and Done', () => {
  for (const reason of ['first', 'mode']) assert.deepEqual(ids(steps({ reason, defaultMode: null })), ['mode', 'claude', 'done'], reason);
});

test('with a default mode, the menu shows Claude Code and Done, and missing git only Done', () => {
  assert.deepEqual([ids(steps({ reason: 'menu' })), ids(steps({ reason: 'git' }))], [['claude', 'done'], ['done']]);
});

test('without a default mode or words, the steps are the mode question alone, until a mode gives the words', () => {
  assert.deepEqual(ids(steps({ defaultMode: null, words: null })), ['mode']);
});

test('the location step shows only away from a place that stays, before git', () => {
  const lists = ['stable', 'translocated', 'readOnly'].map((location) => ids(steps({ reason: 'git', setup: setupReply({ git: 'missing', location }) })));

  assert.deepEqual(lists, [['git', 'done'], ['location', 'git', 'done'], ['location', 'git', 'done']]);
});

test('the git step shows while git is missing or installing, for each reason, and Claude Code not for missing git', () => {
  for (const git of ['missing', 'installing']) {
    const setup = setupReply({ git });

    assert.deepEqual(ids(steps({ reason: 'first', defaultMode: null, setup })), ['mode', 'git', 'claude', 'done'], git);
    assert.deepEqual(ids(steps({ reason: 'menu', setup })), ['git', 'claude', 'done'], git);
    assert.deepEqual(ids(steps({ reason: 'git', setup })), ['git', 'done'], git);
  }
});

test('the shown steps stay once built: the git step stays after git is found, with Git is ready\'s content', () => {
  const shown = ids(steps({ reason: 'git', setup: setupReply({ git: 'installing' }) }));
  const after = steps({ reason: 'git', setup: setupReply(), shown });

  assert.deepEqual(ids(after), ['git', 'done']);
  assert.equal(after[0].content.find((block) => block.kind === 'row').row.status, 'Installed');
});

test('an unknown reason or words throws, naming what was expected', () => {
  assert.throws(() => steps({ reason: 'launch' }), /setupSteps: expected reason to be first, mode, git or menu, got "launch"/);
  assert.throws(() => steps({ words: 'plain' }), /setupSteps: expected words to be gitTerms or plainWords, got "plain"/);
});

test('the mode step takes the question\'s heading and leaves its buttons to the question', () => {
  const mode = step('mode', { defaultMode: null });

  assert.deepEqual([mode.title, mode.content, mode.buttons], ['How will you use Heres?', [], []]);
});

test('the location step shows the location row after why it matters, with Continue, in both vocabularies', () => {
  const setup = setupReply({ location: 'translocated' });
  const location = step('location', { setup });
  const plain = step('location', { setup, words: 'plainWords' });

  assert.equal(location.title, 'Where Heres runs from');
  assert.match(texts(location), /translocated or read-only/);
  assert.match(texts(plain), /Applications folder, not in your Downloads or on its disk image/);
  for (const candidate of [location, plain]) {
    assert.deepEqual(candidate.content.map((block) => block.kind), ['text', 'row']);
    assert.match(candidate.content[1].row.detail.join(' '), /Quit Heres, drag it to Applications and open it from there\./);
    assert.deepEqual(candidate.buttons, [{ id: 'continue', label: 'Continue', enabled: true, primary: true }]);
  }
});

test('the git step shows the git row in its vocabulary: the Command Line Tools and Homebrew, or Apple\'s download and its minutes', () => {
  const setup = setupReply({ git: 'missing' });
  const git = step('git', { setup });
  const plain = step('git', { setup, words: 'plainWords' });

  assert.deepEqual([git.title, plain.title], ['Git', 'Folder history']);
  const [gitRow, plainRow] = [git, plain].map((candidate) => candidate.content.find((block) => block.kind === 'row').row);
  assert.match(gitRow.detail.join(' '), /Command Line Developer Tools.*Homebrew/);
  assert.deepEqual(gitRow.command, { text: 'brew install git', label: 'Copy' });
  assert.match(plainRow.detail.join(' '), /free download from Apple.*click Install, agree to the license.*several minutes/);
  assert.equal(plainRow.command, null);
});

test('the git step\'s Continue is enabled once git is found, and Skip for Now shows until then', () => {
  const shown = ['git', 'done'];
  const states = ['missing', 'installing', 'found'].map((git) => buttons(step('git', { reason: 'git', setup: setupReply({ git }), shown })));

  assert.deepEqual(states, [
    [['skip', true], ['continue', false]],
    [['skip', true], ['continue', false]],
    [['continue', true]],
  ]);
  assert.deepEqual(step('git', { setup: setupReply({ git: 'missing' }) }).buttons.map((button) => [button.label, button.primary]), [
    ['Skip for Now', false],
    ['Continue', true],
  ]);
});

test('the Claude Code step shows the Claude Code row in its vocabulary, with the terminal command only in git terms', () => {
  const claude = step('claude');
  const plain = step('claude', { words: 'plainWords' });
  const [gitRow, plainRow] = [claude, plain].map((candidate) => candidate.content.find((block) => block.kind === 'row').row);

  assert.deepEqual([claude.title, plain.title], ['Claude Code', 'Claude']);
  assert.deepEqual([gitRow.actions.map((action) => action.label), gitRow.command.text], [['Connect…'], TERMINAL]);
  assert.match(plainRow.detail.join(' '), /lets Claude read your comments and show what it's doing in Heres/);
  assert.equal(plainRow.command, null);
});

test('the Claude Code step shows the Claude app row under Claude Code\'s, in each state and vocabulary', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    for (const claudeApp of CLAUDE_APP_STATES) {
      const claude = step('claude', { setup: setupReply({ claudeApp }), words });
      const shown = claude.content.filter((block) => block.kind === 'row').map((block) => block.row);

      assert.deepEqual(shown.map((candidate) => candidate.id), ['claude', 'claudeApp'], `${words} ${claudeApp}`);
      assert.deepEqual(shown[1], row('claudeApp', { setup: setupReply({ claudeApp }), words }), `${words} ${claudeApp}`);
    }
  }
});

test('no step of the assistant shows the cloud row', () => {
  const setup = setupReply({ git: 'missing', location: 'translocated' });
  for (const words of ['gitTerms', 'plainWords']) {
    const shown = steps({ defaultMode: null, setup, words }).flatMap((candidate) => candidate.content.filter((block) => block.kind === 'row'));

    assert.deepEqual(shown.map((block) => block.row.id), ['location', 'git', 'claude', 'claudeApp'], words);
  }
});

test('the Claude Code step\'s Claude app row says to finish in Claude\'s window after it opens, and its failure shows under the step', () => {
  const claude = step('claude', { claudeAppOpened: true, errors: { claude: 'The Claude app isn\'t installed.' } });
  const app = claude.content.find((block) => block.kind === 'row' && block.row.id === 'claudeApp').row;

  assert.equal(app.detail.at(-1), 'Finish in Claude\'s window.');
  assert.deepEqual([claude.error, app.error], ['The Claude app isn\'t installed.', null]);
});

test('the Claude Code row offers Connect…, Reconnect… or Copy Commands by state', () => {
  const states = [claudeReply('notFound'), claudeReply(), claudeReply('disabled', { version: '0.3.1' }), connected];
  const labels = states.map((status) => step('claude', { claude: status }).content.find((block) => block.kind === 'row').row.actions[0].label);

  assert.deepEqual(labels, ['Copy Commands', 'Connect…', 'Connect…', 'Reconnect…']);
});

test('the Claude Code step\'s Continue is enabled once connected or with nothing to connect, and Not Now shows until connected', () => {
  const states = [claudeReply('notFound'), claudeReply(), claudeReply('disabled', { version: '0.3.1' }), connected, claudeReply('failed', { message: 'x' })];

  assert.deepEqual(
    states.map((status) => buttons(step('claude', { claude: status }))),
    [
      [['notNow', true], ['continue', true]],
      [['notNow', true], ['continue', false]],
      [['notNow', true], ['continue', false]],
      [['continue', true]],
      [['notNow', true], ['continue', false]],
    ],
  );
});

test('away from a place that stays, the Claude Code step says to move Heres, not to see the row above', () => {
  for (const words of ['gitTerms', 'plainWords']) {
    const detail = step('claude', { setup: setupReply({ location: 'readOnly' }), words }).content[0].row.detail.join(' ');

    assert.match(detail, /needs Heres to run from Applications: quit Heres, drag it there and open it from there\./, words);
    assert.doesNotMatch(detail, /above/, words);
  }
});

test('the Done step in git terms offers Open Repository… and the command that links heres, with Copy', () => {
  const done = step('done');

  assert.deepEqual(done.buttons, [
    { id: 'close', label: 'Close', enabled: true, primary: false },
    { id: 'openFolder', label: 'Open Repository…', enabled: true, primary: true },
  ]);
  const command = done.content.find((block) => block.kind === 'command');
  assert.deepEqual(command, { kind: 'command', id: 'done', text: `ln -s ${HELPERS}/heres ~/.local/bin/heres`, label: 'Copy' });
  assert.match(texts(done), /~\/\.local\/bin/);
  assert.match(texts(done), /Heres ▸ Settings… chooses what Heres adds to an agent's context/);
  assert.match(texts(done), /checks GitHub Releases/);
});

test('the Done step in plain words offers Open Your Project Folder…, without a command, and where Settings is', () => {
  const done = step('done', { words: 'plainWords' });

  assert.deepEqual(done.buttons.map((button) => button.label), ['Close', 'Open Your Project Folder…']);
  assert.deepEqual(done.content.map((block) => block.kind), ['text', 'toggle', 'text', 'text']);
  assert.match(texts(done), /Heres ▸ Settings… changes these choices later/);
});

test('the Done step\'s command quotes helpers that need quoting', () => {
  const setup = { ...setupReply(), helpers: "/Users/a b/Applications/Heres.app/Contents/Helpers" };

  const command = step('done', { setup }).content.find((block) => block.kind === 'command');

  assert.equal(command.text, "ln -s '/Users/a b/Applications/Heres.app/Contents/Helpers/heres' ~/.local/bin/heres");
});

test('the Done step says Heres can\'t open folders while git isn\'t found, as after Skip for Now', () => {
  for (const git of ['missing', 'installing']) {
    const setup = setupReply({ git });
    const [done, plain] = ['gitTerms', 'plainWords'].map((words) => step('done', { setup, words }));

    assert.match(done.content.find((block) => block.kind === 'note').text, /can't open repositories until git is installed/, git);
    assert.match(plain.content.find((block) => block.kind === 'note').text, /can't open folders until/, git);
  }
  assert.equal(step('done').content.some((block) => block.kind === 'note'), false);
});

test('the Done step shows the update switch and what it contacts, before where Settings is, only where Heres can install', () => {
  const done = step('done');
  const plain = step('done', { words: 'plainWords', setup: setupReply({ automatic: false }) });
  const at = done.content.findIndex((block) => block.kind === 'toggle');

  assert.deepEqual(done.content[at], { kind: 'toggle', id: 'updates', label: 'Check for updates automatically', on: true, enabled: true });
  assert.deepEqual(done.content[at + 1], { kind: 'text', text: 'Once a day, Heres checks GitHub Releases for a newer version.' });
  assert.match(done.content[at + 2].text, /^Heres ▸ Settings…/);
  assert.equal(plain.content.find((block) => block.kind === 'toggle').on, false);
  assert.match(texts(plain), /Once a day, Heres asks GitHub whether a new version is out\./);
  for (const eligibility of ['homebrew', 'unsigned', 'translocated', 'readOnly', 'notWritable']) {
    const other = step('done', { setup: setupReply({ eligibility }) });

    assert.equal(other.content.some((block) => block.kind === 'toggle'), false, eligibility);
    assert.doesNotMatch(texts(other), /GitHub/, eligibility);
  }
});

test('the Done step\'s switch is disabled while its write is in flight', () => {
  const done = step('done', { busy: new Set(['setUpdateCheck']) });

  assert.equal(done.content.find((block) => block.kind === 'toggle').enabled, false);
});

test('a step\'s button or copy in flight is disabled or says Copied, and a failed action\'s message shows under its step alone', () => {
  const busy = new Set(['openFolder', 'command:done']);
  const done = step('done', { busy, errors: { done: 'The Open panel failed.' } });
  const claude = step('claude', { busy: new Set(['connect']), errors: { done: 'The Open panel failed.' } });

  assert.deepEqual(buttons(done), [['close', true], ['openFolder', false]]);
  assert.equal(done.content.find((block) => block.kind === 'command').label, 'Copied');
  assert.deepEqual([done.error, claude.error], ['The Open panel failed.', null]);
  assert.deepEqual(claude.content.find((block) => block.kind === 'row').row.actions, [{ id: 'connect', label: 'Connecting…', enabled: false }]);
});

test('a row\'s failed action shows under its step, not twice under its row', () => {
  const claude = step('claude', { errors: { claude: 'Claude Code wasn\'t found.' } });

  assert.deepEqual([claude.error, claude.content.find((block) => block.kind === 'row').row.error], ['Claude Code wasn\'t found.', null]);
});

test('the window is Welcome to Heres for a first launch, else Set Up Heres', () => {
  assert.deepEqual(['first', 'mode', 'git', 'menu'].map(setupWindowTitle), ['Welcome to Heres', 'Set Up Heres', 'Set Up Heres', 'Set Up Heres']);
});

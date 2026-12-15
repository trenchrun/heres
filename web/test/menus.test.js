import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  commitMenu, detailsMenu, diffMenu, fileActionsMenu, fileMenu, joinMenus, narrowReport, refMenu, unsavedMenu, worktreeMenu,
} from '../js/menus.js';
import { parseVersions, versionEntries } from '../js/kept-versions.js';
import { branchRows, labelRow } from '../js/branches.js';
import { parseLog, parseRefs, parseRemotes, parseTracks, parseUpstreams, parseWorktrees } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const scripted = loadFixtures();
const { overview } = recorded(scripted, 'worktrees', { full: true });
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const entryOf = (path) => overview.worktrees.find((entry) => entry.path === path);
const root = '/fixtures/scripted';
const known = { root, baseName: 'origin/main', count: 2, hints: [] };
const titles = (menu) => menu.items.map((item) => (item.separator ? '—' : item.copy ? '[Copy]' : item.title));
const enabled = (menu, id) => menu.items.find((item) => item.id === id).enabled;
const actions = (menu) => Object.fromEntries(menu.actions);
const refsReply = recorded(scripted, 'refs');
const { refs, head } = parseRefs(refsReply);
const branchFacts = {
  refs,
  head,
  upstreams: parseUpstreams(refsReply),
  tracks: parseTracks(recorded(scripted, 'tracks')),
  remotes: parseRemotes(refsReply),
  worktrees: parseWorktrees(refsReply),
  root,
  busy: null,
};
const tipOf = (name) => refs.find((ref) => ref.name === name).hash;
const labelMenu = (ref, text, { facts = branchFacts, busy = null } = {}) => refMenu({ ref, text }, { row: labelRow(ref, branchRows(facts, git)), busy }, git);

test('worktreeMenu for the shown worktree disables Switch to Worktree and lists the rest enabled', () => {
  assert.deepEqual(worktreeMenu(entryOf(root), { ...known, count: 16 }, git).items, [
    { id: 'switch', title: 'Switch to Worktree', enabled: false },
    { id: 'work', title: 'Review Work Since origin/main', enabled: true },
    { id: 'uncommitted', title: 'Show Uncommitted Changes', enabled: true },
    { separator: true },
    { id: 'copy-path', title: 'Copy Path', enabled: true },
    { id: 'copy-branch', title: 'Copy Branch Name', enabled: true },
    { id: 'reveal', title: 'Reveal in Finder', enabled: true },
  ]);
});

test('worktreeMenu for another worktree switches to it, opens its work or changes, copies its path and branch, and reveals it', () => {
  const menu = worktreeMenu(entryOf('/fixtures/y'), known, git);

  assert.deepEqual(
    { switchEnabled: enabled(menu, 'switch'), actions: actions(menu) },
    {
      switchEnabled: true,
      actions: {
        switch: { kind: 'switch', path: '/fixtures/y' },
        work: { kind: 'work', path: '/fixtures/y' },
        uncommitted: { kind: 'uncommitted', path: '/fixtures/y' },
        'copy-path': { kind: 'copy', text: '/fixtures/y' },
        'copy-branch': { kind: 'copy', text: 'y' },
        reveal: { kind: 'reveal', path: '/fixtures/y' },
      },
    },
  );
});

test('worktreeMenu without a base reads Review Work, disabled', () => {
  const menu = worktreeMenu(entryOf('/fixtures/y'), { ...known, baseName: null }, git);

  assert.deepEqual(menu.items[1], { id: 'work', title: 'Review Work', enabled: false });
});

test('worktreeMenu while the base is unknown reads Review Work, enabled, for the window to find the base', () => {
  const menu = worktreeMenu(entryOf('/fixtures/y'), { ...known, baseName: undefined }, git);

  assert.deepEqual(menu.items[1], { id: 'work', title: 'Review Work', enabled: true });
});

test('worktreeMenu disables Show Uncommitted Changes for a clean worktree, and enables it while the count is unknown', () => {
  const at = (count) => enabled(worktreeMenu(entryOf('/fixtures/z'), { ...known, count }, git), 'uncommitted');

  assert.deepEqual([at(0), at(null)], [false, true]);
});

test('worktreeMenu for a detached worktree has no Copy Branch Name', () => {
  assert.deepEqual(titles(worktreeMenu(entryOf('/fixtures/agent-detached'), known, git)), [
    'Switch to Worktree',
    'Review Work Since origin/main',
    'Show Uncommitted Changes',
    '—',
    'Copy Path',
    'Reveal in Finder',
  ]);
});

test('worktreeMenu for a prunable worktree holds only Copy Path and Remove Worktree…, which removes its record', () => {
  const stale = entryOf('/fixtures/stale');
  const menu = worktreeMenu(stale, { ...known, count: null, hints: stale.hints }, git);

  assert.deepEqual(
    { titles: titles(menu), actions: actions(menu) },
    {
      titles: ['Copy Path', '—', 'Remove Worktree…'],
      actions: {
        'copy-path': { kind: 'copy', text: '/fixtures/stale' },
        remove: { kind: 'remove', path: '/fixtures/stale', head: '90f7e0162aba2c113d4411f319351168df4939b2', agentSession: false },
      },
    },
  );
});

test('worktreeMenu replaces a remove hint\'s copy item with Remove Worktree… after a separator, telling whether a session is open', () => {
  const squashed = entryOf('/fixtures/squashed');
  const menu = worktreeMenu(squashed, { ...known, count: 0, hints: squashed.hints, agentSession: true }, git);

  assert.deepEqual(
    { titles: titles(menu).slice(-2), enabled: enabled(menu, 'remove'), remove: menu.actions.get('remove') },
    {
      titles: ['—', 'Remove Worktree…'],
      enabled: true,
      remove: { kind: 'remove', path: '/fixtures/squashed', head: 'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77', agentSession: true },
    },
  );
});

test('worktreeMenu disables Remove Worktree… on the page\'s own worktree and while an action runs', () => {
  const squashed = entryOf('/fixtures/squashed');
  const at = (context) => enabled(worktreeMenu(squashed, { ...known, hints: squashed.hints, ...context }, git), 'remove');

  assert.deepEqual([at({ root: '/fixtures/squashed' }), at({ busy: 'A fetch is running.' })], [false, false]);
});

test('worktreeMenu copies an unlock hint\'s command after a separator', () => {
  const unlock = { kind: 'unlock', command: "git -C '/fixtures/scripted/.git' worktree unlock '/fixtures/x'" };
  const menu = worktreeMenu(entryOf('/fixtures/x'), { ...known, hints: [unlock] }, git);

  assert.deepEqual(
    { titles: titles(menu).slice(-2), unlock: menu.actions.get('copy-unlock') },
    { titles: ['—', 'Copy Unlock Command'], unlock: { kind: 'copy', text: unlock.command } },
  );
});

test('commitMenu sends the commit, starts a new branch at it, restores or saves it, then copies the full hash, the subject and the commit\'s link', () => {
  const commit = commits.find((candidate) => candidate.subject === 'Rename util');
  const menu = commitMenu(commit, git);

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'send-commit', title: 'Send Commit to Agent', enabled: true },
        { separator: true },
        { id: 'new-branch', title: 'New Branch from Here…', enabled: true },
        { id: 'get-back', title: 'Restore Files from This Commit…', enabled: true },
        { id: 'save-copy', title: 'Save Commit as Zip…', enabled: true },
        { separator: true },
        { id: 'copy-hash', title: 'Copy Hash', enabled: true },
        { id: 'copy-subject', title: 'Copy Subject', enabled: true },
        { id: 'copy-link', title: 'Copy Link', enabled: true },
      ],
      actions: {
        'send-commit': { kind: 'send', scope: { commit: { hash: commit.hash, parents: commit.parents } } },
        'new-branch': { kind: 'newBranch', start: commit.hash },
        'get-back': { kind: 'getBack', commit: commit.hash },
        'save-copy': { kind: 'saveCopy', commit: commit.hash },
        'copy-hash': { kind: 'copy', text: commit.hash },
        'copy-subject': { kind: 'copy', text: 'Rename util' },
        'copy-link': { kind: 'link', commit: commit.hash },
      },
    },
  );
});

test('commitMenu disables Copy Subject for a commit without a message', () => {
  const commit = commits.find((candidate) => candidate.subject === '');

  assert.equal(enabled(commitMenu(commit, git), 'copy-subject'), false);
});

test('commitMenu disables Restore and Save while the gate blocks them, leaving the other items', () => {
  const commit = commits.find((candidate) => candidate.subject === 'Rename util');
  const menu = commitMenu(commit, git, { busy: 'A fetch is running.' });

  assert.deepEqual(
    menu.items.filter((item) => !item.separator).map((item) => [item.id, item.enabled]),
    [['send-commit', true], ['new-branch', true], ['get-back', false], ['save-copy', false], ['copy-hash', true], ['copy-subject', true], ['copy-link', true]],
  );
});

test('commitMenu and worktreeMenu take their titles from plain words', () => {
  const plain = WORDS.plainWords;
  const commit = commits.find((candidate) => candidate.subject === 'Rename util');

  assert.deepEqual(
    [titles(commitMenu(commit, plain)), titles(worktreeMenu(entryOf('/fixtures/y'), known, plain)).slice(0, 3)],
    [
      ['Send Version to Agent', '—', 'New Draft from Here…', 'Get This Version Back…', 'Save a Copy…', '—', 'Copy Version ID', 'Copy Summary',
        'Copy Link'],
      ["Open This Draft's Folder", 'Review Work Since origin/main', 'Show Changes Not Saved as a Version Yet'],
    ],
  );
});

test('refMenu copies the label\'s name', () => {
  const menu = refMenu({ ref: 'refs/remotes/origin/main', text: 'origin/main' }, {}, git);

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    { items: [{ id: 'copy-name', title: 'Copy Name', enabled: true }], actions: { 'copy-name': { kind: 'copy', text: 'origin/main' } } },
  );
});

test('refMenu offers a local branch\'s label Switch, then Switch and Pull with the behind count, before Copy Name', () => {
  const menu = labelMenu('refs/heads/b', 'b');
  const target = { branch: 'refs/heads/b', tip: tipOf('refs/heads/b') };

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'switch-branch', title: 'Switch to b', enabled: true },
        { id: 'switch-pull', title: 'Switch to b and Pull ↓3', enabled: true },
        { separator: true },
        { id: 'copy-name', title: 'Copy Name', enabled: true },
      ],
      actions: {
        'switch-branch': { kind: 'switchBranch', target, pull: false },
        'switch-pull': { kind: 'switchBranch', target, pull: true, upstream: 'origin/b' },
        'copy-name': { kind: 'copy', text: 'b' },
      },
    },
  );
});

test('refMenu titles Switch and Pull without a count when the branch isn\'t behind', () => {
  const tracks = new Map([...branchFacts.tracks, ['refs/heads/b', { ahead: 0, behind: 0, gone: false }]]);

  assert.deepEqual(titles(labelMenu('refs/heads/b', 'b', { facts: { ...branchFacts, tracks } })), ['Switch to b', 'Switch to b and Pull', '—', 'Copy Name']);
});

test('refMenu offers a local branch\'s label Switch alone without an upstream, or while its counts are unknown', () => {
  assert.deepEqual(
    [titles(labelMenu('refs/heads/c', 'c')), titles(labelMenu('refs/heads/b', 'b', { facts: { ...branchFacts, tracks: null } }))],
    [
      ['Switch to c', '—', 'Copy Name'],
      ['Switch to b', '—', 'Copy Name'],
    ],
  );
});

test('refMenu offers an untracked remote branch\'s label Check Out, which creates a local branch tracking it', () => {
  const menu = labelMenu('refs/remotes/origin/remote-only', 'origin/remote-only');
  const target = { remote: 'refs/remotes/origin/remote-only', tip: tipOf('refs/remotes/origin/remote-only') };

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'check-out', title: 'Check Out origin/remote-only', enabled: true },
        { separator: true },
        { id: 'copy-name', title: 'Copy Name', enabled: true },
      ],
      actions: {
        'check-out': { kind: 'switchBranch', target, pull: false },
        'copy-name': { kind: 'copy', text: 'origin/remote-only' },
      },
    },
  );
});

test('refMenu disables a remote branch\'s label item, titled with the reason, when its local name is taken', () => {
  const taken = { name: 'refs/heads/remote-only', short: 'remote-only', kind: 'branch', hash: tipOf('refs/heads/c'), current: false };
  const menu = labelMenu('refs/remotes/origin/remote-only', 'origin/remote-only', { facts: { ...branchFacts, refs: [...refs, taken] } });

  assert.deepEqual(menu.items, [
    { id: 'check-out', title: 'A local branch remote-only already exists.', enabled: false },
    { separator: true },
    { id: 'copy-name', title: 'Copy Name', enabled: true },
  ]);
});

test('refMenu offers a tracked remote branch\'s label Switch to the local branch that tracks it, without Switch and Pull', () => {
  const menu = labelMenu('refs/remotes/origin/b', 'origin/b');

  assert.deepEqual(
    { titles: titles(menu), actions: actions(menu) },
    {
      titles: ['Switch to b', '—', 'Copy Name'],
      actions: {
        'switch-branch': { kind: 'switchBranch', target: { branch: 'refs/heads/b', tip: tipOf('refs/heads/b') }, pull: false },
        'copy-name': { kind: 'copy', text: 'origin/b' },
      },
    },
  );
});

test('refMenu offers no switch items on the checked-out branch\'s label or the remote branch it tracks', () => {
  assert.deepEqual(
    [titles(labelMenu('refs/heads/main', 'main')), titles(labelMenu('refs/remotes/origin/main', 'origin/main'))],
    [['Copy Name'], ['Copy Name']],
  );
});

test('refMenu offers no switch items on a remote branch\'s label when the branch tracking it is checked out in another worktree', () => {
  const remote = { name: 'refs/remotes/origin/x', short: 'origin/x', kind: 'remote', hash: tipOf('refs/heads/x'), current: false };
  const upstreams = new Map([...branchFacts.upstreams, ['refs/heads/x', 'refs/remotes/origin/x']]);

  assert.deepEqual(titles(labelMenu('refs/remotes/origin/x', 'origin/x', { facts: { ...branchFacts, refs: [...refs, remote], upstreams } })), ['Copy Name']);
});

test('refMenu shows the switch items disabled while another action runs', () => {
  const busy = 'A fetch is running.';
  const menus = [labelMenu('refs/heads/b', 'b', { busy }), labelMenu('refs/remotes/origin/remote-only', 'origin/remote-only', { busy })];

  assert.deepEqual(
    menus.map((menu) => menu.items.filter((item) => item.id !== undefined).map(({ title, enabled }) => ({ title, enabled }))),
    [
      [
        { title: 'Switch to b', enabled: false },
        { title: 'Switch to b and Pull ↓3', enabled: false },
        { title: 'Copy Name', enabled: true },
      ],
      [
        { title: 'Check Out origin/remote-only', enabled: false },
        { title: 'Copy Name', enabled: true },
      ],
    ],
  );
});

test('refMenu keeps a tag\'s label to Copy Name', () => {
  assert.deepEqual(titles(labelMenu('refs/tags/v0.1', 'v0.1')), ['Copy Name']);
});

test('joinMenus puts a separator between the menus and keeps each item\'s action', () => {
  const commit = commits[0];
  const menu = joinMenus(refMenu({ ref: 'refs/heads/main', text: 'main' }, {}, git), commitMenu(commit, git));

  assert.deepEqual(
    { titles: titles(menu), actions: actions(menu) },
    {
      titles: ['Copy Name', '—', 'Send Commit to Agent', '—', 'New Branch from Here…', 'Restore Files from This Commit…', 'Save Commit as Zip…',
        '—', 'Copy Hash', 'Copy Subject', 'Copy Link'],
      actions: {
        'copy-name': { kind: 'copy', text: 'main' },
        'send-commit': { kind: 'send', scope: { commit: { hash: commit.hash, parents: commit.parents } } },
        'new-branch': { kind: 'newBranch', start: commit.hash },
        'get-back': { kind: 'getBack', commit: commit.hash },
        'save-copy': { kind: 'saveCopy', commit: commit.hash },
        'copy-hash': { kind: 'copy', text: commit.hash },
        'copy-subject': { kind: 'copy', text: commit.subject },
        'copy-link': { kind: 'link', commit: commit.hash },
      },
    },
  );
});

test('joinMenus keeps a worktree menu\'s separators and its disabled items', () => {
  const menu = joinMenus(worktreeMenu(entryOf(root), known, git), commitMenu(commits[0], git));

  assert.deepEqual(
    { titles: titles(menu), switchEnabled: enabled(menu, 'switch') },
    {
      titles: [
        'Switch to Worktree',
        'Review Work Since origin/main',
        'Show Uncommitted Changes',
        '—',
        'Copy Path',
        'Copy Branch Name',
        'Reveal in Finder',
        '—',
        'Send Commit to Agent',
        '—',
        'New Branch from Here…',
        'Restore Files from This Commit…',
        'Save Commit as Zip…',
        '—',
        'Copy Hash',
        'Copy Subject',
        'Copy Link',
      ],
      switchEnabled: false,
    },
  );
});

test('joinMenus gives an id another menu already uses a distinct one, standing for its own action', () => {
  const [first, second] = commits;
  const menu = joinMenus(commitMenu(first, git), commitMenu(second, git));
  const ids = menu.items.filter((item) => !item.separator).map((item) => item.id);

  assert.deepEqual(
    { distinct: new Set(ids).size === ids.length, second: ids.slice(7).map((id) => menu.actions.get(id)) },
    {
      distinct: true,
      second: [
        { kind: 'send', scope: { commit: { hash: second.hash, parents: second.parents } } },
        { kind: 'newBranch', start: second.hash },
        { kind: 'getBack', commit: second.hash },
        { kind: 'saveCopy', commit: second.hash },
        { kind: 'copy', text: second.hash },
        { kind: 'copy', text: second.subject },
        { kind: 'link', commit: second.hash },
      ],
    },
  );
});

test('joinMenus keeps a Copy item and an item\'s shortcut', () => {
  const diff = diffMenu({ place: { kind: 'uncommitted' }, file: { path: 'a.txt' }, lines: [], column: null, hasText: true, drafts: 0 });
  const menu = joinMenus(diff, refMenu({ ref: 'refs/heads/main', text: 'main' }, {}, git));

  assert.deepEqual(menu.items.slice(0, 4), [
    { id: 'send', title: 'Send File to Agent', enabled: true, shortcut: 'sendSelection' },
    { id: 'comment', title: 'Comment on File', enabled: true, shortcut: 'addComment' },
    { separator: true },
    { copy: true },
  ]);
});

const hashA = 'a'.repeat(40);
const hashB = 'b'.repeat(40);
const hashC = 'c'.repeat(40);
const commitPlace = { kind: 'commit', hash: hashA, parent: hashB, firstParent: hashB };
const file = { path: 'src/app.js', oldPath: null };
const changed = [
  { kind: ' ', old: 9, new: 9, text: 'keep' },
  { kind: '-', old: 10, new: null, text: 'old' },
  { kind: '+', old: null, new: 10, text: 'new' },
];
const shown = (fields = {}) => diffMenu({ place: commitPlace, file, lines: changed, column: null, hasText: false, drafts: 0, ...fields });

test('diffMenu on lines of a commit against its first parent sends and comments with their shortcuts, links to the lines and copies the path', () => {
  const menu = shown();

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'send', title: 'Send Lines to Agent', enabled: true, shortcut: 'sendSelection' },
        { id: 'comment', title: 'Comment on Lines', enabled: true, shortcut: 'addComment' },
        { separator: true },
        { id: 'copy-link', title: 'Copy Link to Lines', enabled: true },
        { id: 'copy-path', title: 'Copy Path', enabled: true },
      ],
      actions: {
        send: { kind: 'sendSelection' },
        comment: { kind: 'addComment' },
        'copy-link': { kind: 'link', commit: hashA, file: 'src/app.js', lines: { side: 'new', start: 9, end: 10 } },
        'copy-path': { kind: 'copy', text: 'src/app.js' },
      },
    },
  );
});

test('diffMenu without lines acts on the file and links to it', () => {
  const menu = shown({ lines: [] });

  assert.deepEqual(
    { titles: titles(menu), link: menu.actions.get('copy-link') },
    {
      titles: ['Send File to Agent', 'Comment on File', '—', 'Copy Link to File', 'Copy Path'],
      link: { kind: 'link', commit: hashA, file: 'src/app.js' },
    },
  );
});

test('diffMenu offers Send Review with its shortcut while the review holds drafts, and not without', () => {
  const review = (drafts) => shown({ drafts }).items.find((item) => item.id === 'send-review');

  assert.deepEqual(
    { drafts: review(2), none: review(0), action: shown({ drafts: 1 }).actions.get('send-review') },
    {
      drafts: { id: 'send-review', title: 'Send Review to Agent', enabled: true, shortcut: 'sendReview' },
      none: undefined,
      action: { kind: 'sendReview' },
    },
  );
});

test('diffMenu offers Copy after the separator with a text selection, and not without', () => {
  assert.deepEqual([titles(shown({ hasText: true })).slice(2, 4), titles(shown()).slice(2, 4)], [
    ['—', '[Copy]'],
    ['—', 'Copy Link to Lines'],
  ]);
});

test('diffMenu has no Copy Link for the uncommitted changes, a range to the working tree or a merge against its second parent', () => {
  const places = [
    { kind: 'uncommitted' },
    { kind: 'range', base: hashB, head: null },
    { kind: 'commit', hash: hashA, parent: hashC, firstParent: hashB },
  ];

  assert.deepEqual(
    places.map((place) => titles(shown({ place }))),
    places.map(() => ['Send Lines to Agent', 'Comment on Lines', '—', 'Copy Path']),
  );
});

test('diffMenu links a range between two commits to its head against its base', () => {
  const menu = shown({ place: { kind: 'range', base: hashB, head: hashA } });

  assert.deepEqual(menu.actions.get('copy-link'), {
    kind: 'link',
    commit: hashA,
    base: hashB,
    file: 'src/app.js',
    lines: { side: 'new', start: 9, end: 10 },
  });
});

const shownReport = {
  commit: hashA,
  parent: hashC,
  file,
  lines: changed,
  truncated: true,
  uncommitted: false,
  range: false,
  note: { number: 1, count: 2, text: 'Look here' },
};
const firstParentReport = { commit: hashB, parent: hashC, file: null, lines: [], truncated: false, uncommitted: false, range: false, note: null };

test('narrowReport to the place drops the file, the lines and the note', () => {
  assert.deepEqual(narrowReport(shownReport, { place: true }), { ...shownReport, file: null, lines: [], truncated: false, note: null });
});

test('narrowReport to a file swaps in that file and drops the lines and the note', () => {
  const renamed = { path: 'src/new.js', oldPath: 'src/old.js' };

  assert.deepEqual(narrowReport(shownReport, { file: renamed }), { ...shownReport, file: renamed, lines: [], truncated: false, note: null });
});

test('narrowReport to the shown commit keeps the parent it is shown against', () => {
  const scope = { commit: { hash: hashA, parents: [hashB, hashC] } };

  assert.deepEqual(narrowReport(shownReport, scope), { ...shownReport, file: null, lines: [], truncated: false, note: null });
});

test('narrowReport to another commit compares it with its first parent, and a root commit with the empty tree', () => {
  assert.deepEqual(
    [narrowReport(shownReport, { commit: { hash: hashB, parents: [hashC, hashA] } }), narrowReport(shownReport, { commit: { hash: hashB, parents: [] } })],
    [firstParentReport, { ...firstParentReport, parent: 'empty' }],
  );
});

test('narrowReport to a commit while the uncommitted changes or a range show compares it with its first parent', () => {
  const uncommitted = { ...shownReport, commit: null, parent: hashB, uncommitted: true };
  const range = { ...shownReport, commit: hashB, parent: hashA, range: true };
  const scope = { commit: { hash: hashB, parents: [hashC] } };

  assert.deepEqual([narrowReport(uncommitted, scope), narrowReport(range, scope)], [firstParentReport, firstParentReport]);
});

const listed = (fields = {}) => fileMenu(file, { place: commitPlace, drafts: 0, ...fields });

test('fileMenu in a commit against its first parent sends and comments on the file, copies its path and links to it', () => {
  const menu = listed();

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'send-file', title: 'Send File to Agent', enabled: true },
        { id: 'comment-file', title: 'Comment on File', enabled: true },
        { separator: true },
        { id: 'copy-path', title: 'Copy Path', enabled: true },
        { id: 'copy-link', title: 'Copy Link to File', enabled: true },
      ],
      actions: {
        'send-file': { kind: 'send', scope: { file: { path: 'src/app.js', oldPath: null } } },
        'comment-file': { kind: 'commentFile', path: 'src/app.js' },
        'copy-path': { kind: 'copy', text: 'src/app.js' },
        'copy-link': { kind: 'link', commit: hashA, file: 'src/app.js' },
      },
    },
  );
});

test('fileMenu offers Send Review with its shortcut while the review holds drafts', () => {
  assert.deepEqual(listed({ drafts: 1 }).items[2], { id: 'send-review', title: 'Send Review to Agent', enabled: true, shortcut: 'sendReview' });
});

test('fileMenu has no Copy Link for the uncommitted changes', () => {
  assert.deepEqual(titles(listed({ place: { kind: 'uncommitted' } })), ['Send File to Agent', 'Comment on File', '—', 'Copy Path']);
});

test('fileMenu links a file of a range between two commits to its head against its base', () => {
  const menu = listed({ place: { kind: 'range', base: hashB, head: hashA } });

  assert.deepEqual(menu.actions.get('copy-link'), { kind: 'link', commit: hashA, base: hashB, file: 'src/app.js' });
});

const offeredActions = {
  getBack: { source: hashB, path: 'img/a.png', enabled: true, reason: null },
  saveCopy: { source: hashB, path: 'img/a.png', name: 'a.png', enabled: true, reason: null },
};

test('fileActionsMenu gets the file back or saves a copy of it from the commit its actions take it from', () => {
  const menu = fileActionsMenu(offeredActions, git);

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [
        { id: 'get-back-file', title: 'Restore This File', enabled: true },
        { id: 'save-copy-file', title: 'Save This File…', enabled: true },
      ],
      actions: {
        'get-back-file': { kind: 'getBack', commit: hashB, file: 'img/a.png' },
        'save-copy-file': { kind: 'saveCopy', commit: hashB, file: 'img/a.png', name: 'a.png' },
      },
    },
  );
});

test('fileActionsMenu takes its titles from plain words, and leaves out an action not offered', () => {
  assert.deepEqual(
    [titles(fileActionsMenu(offeredActions, WORDS.plainWords)), titles(fileActionsMenu({ ...offeredActions, saveCopy: null }, git))],
    [['Get This File Back', 'Save a Copy of This File…'], ['Restore This File']],
  );
});

test('fileActionsMenu disables the actions the gate blocks', () => {
  const blocked = (action) => ({ ...action, enabled: false, reason: 'A fetch is running.' });
  const menu = fileActionsMenu({ getBack: blocked(offeredActions.getBack), saveCopy: blocked(offeredActions.saveCopy) }, git);

  assert.deepEqual([enabled(menu, 'get-back-file'), enabled(menu, 'save-copy-file')], [false, false]);
});

test('fileMenu puts the file\'s actions after Comment on File, before its separator', () => {
  const menu = listed({ actions: offeredActions, words: git });

  assert.deepEqual(
    { titles: titles(menu), getBack: menu.actions.get('get-back-file'), saveCopy: menu.actions.get('save-copy-file') },
    {
      titles: ['Send File to Agent', 'Comment on File', 'Restore This File', 'Save This File…', '—', 'Copy Path', 'Copy Link to File'],
      getBack: { kind: 'getBack', commit: hashB, file: 'img/a.png' },
      saveCopy: { kind: 'saveCopy', commit: hashB, file: 'img/a.png', name: 'a.png' },
    },
  );
});

test('fileMenu has no file actions where none are offered', () => {
  const plain = ['Send File to Agent', 'Comment on File', '—', 'Copy Path', 'Copy Link to File'];

  assert.deepEqual(
    [titles(listed({ actions: null, words: git })), titles(listed({ actions: { getBack: null, saveCopy: null }, words: git }))],
    [plain, plain],
  );
});

test('detailsMenu for a commit is its commit menu, behind Copy and a separator with a text selection', () => {
  const commit = commits.find((candidate) => candidate.subject === 'Rename util');
  const commitTitles = ['Send Commit to Agent', '—', 'New Branch from Here…', 'Restore Files from This Commit…', 'Save Commit as Zip…', '—',
    'Copy Hash', 'Copy Subject', 'Copy Link'];

  assert.deepEqual(
    [titles(detailsMenu({ place: commitPlace, commit, hasText: false }, git)), titles(detailsMenu({ place: commitPlace, commit, hasText: true }, git))],
    [commitTitles, ['[Copy]', '—', ...commitTitles]],
  );
});

test('detailsMenu passes the gate\'s state to the commit\'s menu', () => {
  const commit = commits.find((candidate) => candidate.subject === 'Rename util');
  const menu = detailsMenu({ place: commitPlace, commit, hasText: false, busy: 'A fetch is running.' }, git);

  assert.deepEqual([enabled(menu, 'get-back'), enabled(menu, 'save-copy')], [false, false]);
});

test('detailsMenu for the uncommitted changes sends them', () => {
  const menu = detailsMenu({ place: { kind: 'uncommitted' }, commit: null, hasText: false }, git);

  assert.deepEqual(
    { items: menu.items, actions: actions(menu) },
    {
      items: [{ id: 'send-place', title: 'Send Uncommitted Changes to Agent', enabled: true }],
      actions: { 'send-place': { kind: 'send', scope: { place: true } } },
    },
  );
});

test('detailsMenu for a range between two commits sends it and links to its head against its base', () => {
  const menu = detailsMenu({ place: { kind: 'range', base: hashB, head: hashA }, commit: null, hasText: false }, git);

  assert.deepEqual(
    { titles: titles(menu), actions: actions(menu) },
    {
      titles: ['Send Range to Agent', '—', 'Copy Link'],
      actions: { 'send-place': { kind: 'send', scope: { place: true } }, 'copy-link': { kind: 'link', commit: hashA, base: hashB } },
    },
  );
});

test('detailsMenu for a range to the working tree sends it without a link', () => {
  assert.deepEqual(titles(detailsMenu({ place: { kind: 'range', base: hashB, head: null }, commit: null, hasText: false }, git)), ['Send Range to Agent']);
});

test('unsavedMenu offers Keep Versions of This Folder… while the repository doesn\'t keep versions, and nothing while it does', () => {
  const offered = unsavedMenu({ keeps: false }, WORDS.plainWords);

  assert.deepEqual(
    [offered.items, actions(offered), unsavedMenu({ keeps: true }, WORDS.plainWords).items],
    [[{ id: 'keep-versions', title: 'Keep Versions of This Folder…', enabled: true }], { 'keep-versions': { kind: 'keepVersions' } }, []],
  );
});

test('a Heres version\'s commit menu gets it back and saves a copy of it', () => {
  const website = loadFixtures('website');
  const [version] = versionEntries(parseVersions(recorded(website, 'versions')), WORDS.plainWords);
  const menu = actions(commitMenu(version, WORDS.plainWords));

  assert.deepEqual([menu['get-back'], menu['save-copy']], [{ kind: 'getBack', commit: version.hash }, { kind: 'saveCopy', commit: version.hash }]);
});

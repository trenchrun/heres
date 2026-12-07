import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseRefs, parseUpstreams } from '../js/parse.js';
import { actionStates, autoFetchNotice, fetchNotice, pullNotice, trackingLabel, trackingState } from '../js/sync.js';
import { loadFixtures, recorded } from './helpers.js';

const scripted = loadFixtures();
const { refs, head } = parseRefs(recorded(scripted, 'refs'));
const upstreams = parseUpstreams(recorded(scripted, 'refs'));
const tracking = (ahead, behind) => ({ kind: 'tracking', branch: 'main', upstream: 'origin/main', ahead, behind });
const remotes = ['origin'];

function ref(name, hash) {
  const kind = name.startsWith('refs/heads/') ? 'branch' : name.startsWith('refs/remotes/') ? 'remote' : 'tag';
  return { name, short: name.replace(/^refs\/(heads|remotes|tags)\//, ''), kind, hash, current: false };
}

test('trackingState reads main as tracking origin/main with the counts', () => {
  assert.deepEqual(trackingState({ head, refs, upstreams, counts: { ahead: 4, behind: 0 } }), tracking(4, 0));
});

test('trackingState leaves the counts null while they are unknown', () => {
  assert.deepEqual(trackingState({ head, refs, upstreams, counts: null }), tracking(null, null));
});

test('trackingState reads a detached HEAD', () => {
  const detached = { hash: head.hash, ref: null };

  assert.deepEqual(trackingState({ head: detached, refs, upstreams, counts: null }), { kind: 'detached' });
});

test('trackingState reads a branch without an upstream', () => {
  const none = new Map([['refs/heads/main', null]]);

  assert.deepEqual(trackingState({ head, refs, upstreams: none, counts: null }), { kind: 'noUpstream', branch: 'main' });
});

test('trackingState reads an upstream missing from the refs as gone', () => {
  const gone = new Map([['refs/heads/main', 'refs/remotes/origin/old']]);

  assert.deepEqual(trackingState({ head, refs, upstreams: gone, counts: { ahead: 4, behind: 0 } }), {
    kind: 'gone',
    branch: 'main',
    upstream: 'origin/old',
  });
});

test('trackingLabel shows the upstream with the counts that are not zero', () => {
  const texts = [tracking(4, 0), tracking(0, 3), tracking(1, 3), tracking(0, 0)].map((state) => trackingLabel(state).text);

  assert.deepEqual(texts, ['origin/main ↑4', 'origin/main ↓3', 'origin/main ↑1 ↓3', 'origin/main']);
});

test('trackingLabel leaves out counts that are still unknown', () => {
  assert.equal(trackingLabel(tracking(null, null)).text, 'origin/main');
});

test('trackingLabel shows a muted label for a gone upstream and for none, and nothing for a detached HEAD', () => {
  const labels = [
    { kind: 'gone', branch: 'main', upstream: 'origin/old' },
    { kind: 'noUpstream', branch: 'main' },
    { kind: 'detached' },
  ].map((state) => trackingLabel(state) && { text: trackingLabel(state).text, muted: trackingLabel(state).muted });

  assert.deepEqual(labels, [{ text: 'Upstream gone', muted: true }, { text: 'No upstream', muted: true }, null]);
});

test('actionStates enables Fetch when the repo has remotes', () => {
  assert.deepEqual(actionStates({ tracking: tracking(0, 0), remotes, running: null }).fetch, { enabled: true, label: 'Fetch', reason: null });
});

test('actionStates disables Fetch without remotes, saying so', () => {
  const { enabled, reason } = actionStates({ tracking: tracking(0, 0), remotes: [], running: null }).fetch;

  assert.deepEqual({ enabled, reason: /no remotes/.test(reason) }, { enabled: false, reason: true });
});

test('actionStates enables Pull at ↓0 without emphasis', () => {
  assert.deepEqual(actionStates({ tracking: tracking(4, 0), remotes, running: null }).pull, {
    enabled: true,
    label: 'Pull',
    reason: null,
    emphasised: false,
  });
});

test('actionStates labels Pull with the behind count and emphasises it when behind', () => {
  assert.deepEqual(actionStates({ tracking: tracking(0, 3), remotes, running: null }).pull, {
    enabled: true,
    label: 'Pull ↓3',
    reason: null,
    emphasised: true,
  });
});

test('actionStates enables Pull while the counts are unknown', () => {
  const { enabled, label } = actionStates({ tracking: tracking(null, null), remotes, running: null }).pull;

  assert.deepEqual({ enabled, label }, { enabled: true, label: 'Pull' });
});

test('actionStates disables Pull for a diverged branch, naming the branch and upstream', () => {
  const { enabled, emphasised, reason } = actionStates({ tracking: tracking(2, 3), remotes, running: null }).pull;

  assert.deepEqual({ enabled, emphasised, reason: /main.*diverged.*origin\/main/.test(reason) }, { enabled: false, emphasised: false, reason: true });
});

test('actionStates disables Pull for a branch without an upstream or with a gone one, naming the branch', () => {
  const states = [
    { kind: 'noUpstream', branch: 'main' },
    { kind: 'gone', branch: 'main', upstream: 'origin/old' },
  ].map((state) => actionStates({ tracking: state, remotes, running: null }).pull);

  assert.deepEqual(
    states.map(({ enabled, reason }) => ({ enabled, reason: /^main\b/.test(reason) })),
    [
      { enabled: false, reason: true },
      { enabled: false, reason: true },
    ],
  );
});

test('actionStates disables Pull for a detached HEAD, saying so', () => {
  const { enabled, reason } = actionStates({ tracking: { kind: 'detached' }, remotes, running: null }).pull;

  assert.deepEqual({ enabled, reason: /detached/.test(reason) }, { enabled: false, reason: true });
});

test('actionStates disables both actions while one runs and gives the running one its busy label', () => {
  const summary = ['fetch', 'pull'].map((running) => {
    const { fetch, pull } = actionStates({ tracking: tracking(0, 3), remotes, running });
    const reasons = [fetch.reason, pull.reason].every((reason) => /running/.test(reason));
    return { fetch: [fetch.enabled, fetch.label], pull: [pull.enabled, pull.label], reasons };
  });

  assert.deepEqual(summary, [
    { fetch: [false, 'Fetching…'], pull: [false, 'Pull ↓3'], reasons: true },
    { fetch: [false, 'Fetch'], pull: [false, 'Pulling…'], reasons: true },
  ]);
});

test('actionStates enables Download when nothing runs', () => {
  assert.deepEqual(actionStates({ tracking: tracking(0, 0), remotes, running: null }).download, { enabled: true, reason: null });
});

test('actionStates disables Download while a fetch runs, saying so', () => {
  assert.deepEqual(actionStates({ tracking: tracking(0, 0), remotes, running: 'fetch' }).download, { enabled: false, reason: 'A fetch is running.' });
});

test('actionStates disables Fetch and Pull while a download runs, keeping their labels', () => {
  const { fetch, pull } = actionStates({ tracking: tracking(0, 3), remotes, running: 'download' });

  assert.deepEqual(
    [fetch, pull].map(({ enabled, label, reason }) => ({ enabled, label, reason })),
    [
      { enabled: false, label: 'Fetch', reason: 'A download is running.' },
      { enabled: false, label: 'Pull ↓3', reason: 'A download is running.' },
    ],
  );
});

test('actionStates gives each running action its own busy reason', () => {
  const reasons = ['fetch', 'pull', 'download', 'remove', 'cleanUp'].map(
    (running) => actionStates({ tracking: tracking(0, 0), remotes, running }).download.reason,
  );

  assert.deepEqual(reasons, [
    'A fetch is running.',
    'A pull is running.',
    'A download is running.',
    'A worktree is being removed.',
    'A cleanup is running.',
  ]);
});

test('actionStates enables Remove and Clean Up when nothing runs, whatever the tracking and remotes', () => {
  const { remove, cleanUp } = actionStates({ tracking: { kind: 'detached' }, remotes: [], running: null });

  assert.deepEqual([remove, cleanUp], [{ enabled: true, reason: null }, { enabled: true, reason: null }]);
});

test('actionStates disables Remove and Clean Up while any action runs, with its reason', () => {
  const states = ['fetch', 'remove', 'cleanUp'].map((running) => {
    const { remove, cleanUp } = actionStates({ tracking: tracking(0, 0), remotes, running });
    return [remove, cleanUp];
  });

  assert.deepEqual(states, [
    [{ enabled: false, reason: 'A fetch is running.' }, { enabled: false, reason: 'A fetch is running.' }],
    [{ enabled: false, reason: 'A worktree is being removed.' }, { enabled: false, reason: 'A worktree is being removed.' }],
    [{ enabled: false, reason: 'A cleanup is running.' }, { enabled: false, reason: 'A cleanup is running.' }],
  ]);
});

test('actionStates disables Fetch and Pull while a worktree is being removed, keeping their labels', () => {
  const { fetch, pull } = actionStates({ tracking: tracking(0, 3), remotes, running: 'remove' });

  assert.deepEqual(
    [fetch, pull].map(({ enabled, label, reason }) => ({ enabled, label, reason })),
    [
      { enabled: false, label: 'Fetch', reason: 'A worktree is being removed.' },
      { enabled: false, label: 'Pull ↓3', reason: 'A worktree is being removed.' },
    ],
  );
});

test('actionStates enables checkout when nothing runs, whatever the tracking and remotes', () => {
  assert.deepEqual(actionStates({ tracking: { kind: 'detached' }, remotes: [], running: null }).checkout, { enabled: true, reason: null });
});

test('actionStates disables checkout while any other action runs, with its reason', () => {
  const states = ['fetch', 'pull', 'download', 'remove', 'cleanUp'].map(
    (running) => actionStates({ tracking: tracking(0, 0), remotes, running }).checkout,
  );

  assert.deepEqual(states, [
    { enabled: false, reason: 'A fetch is running.' },
    { enabled: false, reason: 'A pull is running.' },
    { enabled: false, reason: 'A download is running.' },
    { enabled: false, reason: 'A worktree is being removed.' },
    { enabled: false, reason: 'A cleanup is running.' },
  ]);
});

test('actionStates disables every action while a branch switch runs, saying so and keeping Fetch\'s and Pull\'s labels', () => {
  const states = actionStates({ tracking: tracking(0, 3), remotes, running: 'checkout' });

  assert.deepEqual(
    Object.fromEntries(Object.entries(states).map(([name, { enabled, label, reason }]) => [name, { enabled, label, reason }])),
    {
      fetch: { enabled: false, label: 'Fetch', reason: 'A branch switch is running.' },
      pull: { enabled: false, label: 'Pull ↓3', reason: 'A branch switch is running.' },
      download: { enabled: false, label: undefined, reason: 'A branch switch is running.' },
      remove: { enabled: false, label: undefined, reason: 'A branch switch is running.' },
      cleanUp: { enabled: false, label: undefined, reason: 'A branch switch is running.' },
      checkout: { enabled: false, label: undefined, reason: 'A branch switch is running.' },
    },
  );
});

test('fetchNotice counts new, updated and removed remote branches and new tags', () => {
  const before = [
    ref('refs/remotes/origin/main', 'a1'),
    ref('refs/remotes/origin/dev', 'b1'),
    ref('refs/remotes/origin/old', 'c1'),
    ref('refs/remotes/origin/same', 'd1'),
    ref('refs/tags/v1', 'e1'),
  ];
  const after = [
    ref('refs/remotes/origin/main', 'a2'),
    ref('refs/remotes/origin/dev', 'b2'),
    ref('refs/remotes/origin/same', 'd1'),
    ref('refs/remotes/origin/new', 'f1'),
    ref('refs/tags/v1', 'e1'),
    ref('refs/tags/v2', 'g1'),
  ];

  assert.equal(fetchNotice(before, after), 'Fetched 1 new branch, 2 updated, 1 removed, 1 new tag.');
});

test('fetchNotice names the branches after the first count', () => {
  const before = [ref('refs/remotes/origin/main', 'a1'), ref('refs/remotes/origin/dev', 'b1'), ref('refs/remotes/origin/old', 'c1')];
  const after = [ref('refs/remotes/origin/main', 'a2'), ref('refs/remotes/origin/dev', 'b2')];

  assert.equal(fetchNotice(before, after), 'Fetched 2 updated branches, 1 removed.');
});

test('fetchNotice says everything was up to date when no remote branch or tag changed', () => {
  assert.equal(fetchNotice(refs, refs), 'Fetched: everything was up to date.');
});

test('fetchNotice ignores local branches', () => {
  const before = [ref('refs/heads/main', 'a1')];
  const after = [ref('refs/heads/main', 'a2'), ref('refs/heads/new', 'b1')];

  assert.equal(fetchNotice(before, after), 'Fetched: everything was up to date.');
});

test('autoFetchNotice is null when no remote branch or tag changed', () => {
  assert.equal(autoFetchNotice({ before: refs, after: refs, error: null }), null);
});

test('autoFetchNotice gives Fetch\'s notice when a remote branch is new', () => {
  const after = [...refs, ref('refs/remotes/origin/new', 'f1')];

  assert.deepEqual(autoFetchNotice({ before: refs, after, error: null }), { text: 'Fetched 1 new branch.', failure: false });
});

test('autoFetchNotice reports git\'s error as a failure', () => {
  const error = "fatal: '/tmp/gone.git' does not appear to be a git repository";

  assert.deepEqual(autoFetchNotice({ before: refs, after: refs, error }), { text: `Fetching on open failed: ${error}`, failure: true });
});

test('pullNotice names the short hashes the branch moved from and to', () => {
  const notice = pullNotice({ branch: 'main', upstream: 'origin/main', before: 'a1b2c3d4e5f6a7b8', after: '0f1e2d3c4b5a6978' });

  assert.equal(notice, 'Pulled origin/main: main moved from a1b2c3d4 to 0f1e2d3c.');
});

test('pullNotice says the branch was already up to date when it did not move', () => {
  const notice = pullNotice({ branch: 'main', upstream: 'origin/main', before: 'a1b2c3d4e5f6a7b8', after: 'a1b2c3d4e5f6a7b8' });

  assert.equal(notice, 'main was already up to date with origin/main.');
});

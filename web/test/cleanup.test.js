import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cleanupButton, cleanupItems, cleanupRequest, cleanupResults, toggleItem } from '../js/cleanup.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;
const { candidates } = recorded(loadFixtures(), 'cleanupCandidates');
const root = '/fixtures/scripted';
const SHOWN = 'Shown in this window: switch to another worktree to remove it';
const session = { state: 'working', since: 0, at: 0, task: null, count: 1 };
const itemsFrom = (options = {}, from = candidates, page = root) => cleanupItems(from, page, options, git).items;
const itemOf = (items, id) => items.find((item) => item.id === id);
const summaryOf = (items) => items.map(({ title, section, ticked, enabled }) => [title, section, ticked, enabled]);
const squashedTip = 'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77';
const staleHead = '90f7e0162aba2c113d4411f319351168df4939b2';
const zHead = 'c7effeb59648ac211da42051d012c0a2197e9252';
const tips = {
  b: 'febaf12d9f043d73cdbfc76f80860e1a948aea25',
  c: 'b6d7e2540e796d0e25826cb8dd8aaa73c63ef316',
  d: '9736af0334843cee12becad3c7b1c5c2ca0e9d26',
  'feature/a': '24369fa3340c21c359606841cd62e8429c2148ef',
};
const noBase = {
  base: null,
  worktrees: candidates.worktrees.filter((worktree) => worktree.reason !== 'merged').map((worktree) => ({ ...worktree, unmerged: null })),
  branches: candidates.branches.filter((branch) => branch.reason === 'upstreamGone').map((branch) => ({ ...branch, unmerged: null })),
  unchecked: 0,
};

test('cleanupItems ticks the safe worktrees and merged branches, and leaves the gone-upstream ones unticked under Check first', () => {
  assert.deepEqual(summaryOf(itemsFrom()), [
    ['squashed', 'worktrees', true, true],
    ['stale', 'worktrees', true, true],
    ['z', 'check', false, true],
    ['b', 'branches', true, true],
    ['c', 'branches', true, true],
    ['d', 'branches', true, true],
    ['feature/a', 'branches', true, true],
    ['squashed', 'branches', true, true],
    ['abandoned', 'check', false, true],
    ['z', 'check', false, false],
  ]);
});

test('cleanupItems describes a gone-upstream worktree by its commits missing from the base, and its branch as removed only with it', () => {
  const items = itemsFrom();

  assert.deepEqual(
    ['worktree:/fixtures/z', 'branch:refs/heads/z'].map((id) => {
      const { detail, reason } = itemOf(items, id);
      return { detail, reason };
    }),
    [
      { detail: 'z · Upstream origin/z is gone · 1 commit not in origin/main', reason: null },
      { detail: 'c7effeb5 · Upstream origin/z is gone · 1 commit not in origin/main · Checked out in z: removed with it', reason: 'Removed only with z' },
    ],
  );
});

test('cleanupItems describes a worktree by its branch and why it can go', () => {
  const items = itemsFrom();

  assert.deepEqual(
    ['worktree:/fixtures/squashed', 'worktree:/fixtures/stale'].map((id) => itemOf(items, id).detail),
    ['squashed · Its changes are in origin/main (c3cd145a)', 'detached · Folder missing'],
  );
});

test('cleanupItems describes a branch by its tip and reason, a tied one by its worktree, and a gone one by its unmerged commits', () => {
  const items = itemsFrom();

  assert.deepEqual(
    ['branch:refs/heads/b', 'branch:refs/heads/squashed', 'branch:refs/heads/abandoned'].map((id) => itemOf(items, id).detail),
    [
      'febaf12d · All its commits are in origin/main',
      'c85b346f · Its changes are in origin/main (c3cd145a) · Checked out in squashed: removed with it',
      'c7effeb5 · Upstream origin/abandoned is gone · 1 commit not in origin/main',
    ],
  );
});

test('cleanupItems ties a branch to the listed worktree that has it checked out', () => {
  const items = itemsFrom();

  assert.deepEqual(items.filter((item) => item.tiedTo !== null).map((item) => [item.id, item.tiedTo]), [
    ['branch:refs/heads/squashed', 'worktree:/fixtures/squashed'],
    ['branch:refs/heads/z', 'worktree:/fixtures/z'],
  ]);
});

test('cleanupItems names the base, and says why without one, listing only the folder-missing and gone-upstream worktrees and gone branches', () => {
  const { header, items } = cleanupItems(noBase, root, {}, git);

  assert.deepEqual({ header, items: items.map((item) => [item.title, item.detail]) }, {
    header: "No base branch: origin/HEAD, main and master don't exist",
    items: [
      ['stale', 'detached · Folder missing'],
      ['z', 'z · Upstream origin/z is gone'],
      ['abandoned', 'c7effeb5 · Upstream origin/abandoned is gone'],
      ['z', 'c7effeb5 · Upstream origin/z is gone · Checked out in z: removed with it'],
    ],
  });
});

test('cleanupItems compares with the base', () => {
  assert.equal(cleanupItems(candidates, root, {}, git).header, 'Compared with origin/main');
});

test('cleanupItems notes the branches past the squash check\'s cap, and nothing when all were checked', () => {
  const notes = [0, 1, 3].map((unchecked) => cleanupItems({ ...candidates, unchecked }, root, {}, git).note);

  assert.deepEqual(notes, [null, "1 older branch wasn't checked for squash merges.", "3 older branches weren't checked for squash merges."]);
});

test('cleanupItems moves a worktree with a session and its branch to Check first, unticked, the branch only with it', () => {
  const items = itemsFrom({ statuses: new Map([['/fixtures/squashed', session]]) });
  const worktree = itemOf(items, 'worktree:/fixtures/squashed');
  const branch = itemOf(items, 'branch:refs/heads/squashed');

  assert.deepEqual(
    [worktree, branch].map(({ section, ticked, enabled, reason }) => ({ section, ticked, enabled, reason })),
    [
      { section: 'check', ticked: false, enabled: true, reason: null },
      { section: 'check', ticked: false, enabled: false, reason: 'Removed only with squashed' },
    ],
  );
});

test('cleanupItems says a Claude Code session is open in a worktree that has one', () => {
  const items = itemsFrom({ statuses: new Map([['/fixtures/squashed', session], ['/fixtures/z', session]]) });

  assert.deepEqual(['worktree:/fixtures/squashed', 'worktree:/fixtures/z'].map((id) => itemOf(items, id).detail), [
    'squashed · Its changes are in origin/main (c3cd145a) · A Claude Code session is open in it',
    'z · Upstream origin/z is gone · 1 commit not in origin/main · A Claude Code session is open in it',
  ]);
});

test('cleanupItems disables the shown worktree and its branch, unticked, with the reason', () => {
  const items = itemsFrom({}, candidates, '/fixtures/squashed');

  assert.deepEqual(
    ['worktree:/fixtures/squashed', 'branch:refs/heads/squashed'].map((id) => {
      const { ticked, enabled, reason } = itemOf(items, id);
      return { ticked, enabled, reason };
    }),
    [
      { ticked: false, enabled: false, reason: SHOWN },
      { ticked: false, enabled: false, reason: SHOWN },
    ],
  );
});

test('cleanupItems disables a shown gone-upstream worktree and its branch under Check first, unticked, with the reason', () => {
  const items = itemsFrom({}, candidates, '/fixtures/z');

  assert.deepEqual(
    ['worktree:/fixtures/z', 'branch:refs/heads/z'].map((id) => {
      const { section, ticked, enabled, reason } = itemOf(items, id);
      return { section, ticked, enabled, reason };
    }),
    [
      { section: 'check', ticked: false, enabled: false, reason: SHOWN },
      { section: 'check', ticked: false, enabled: false, reason: SHOWN },
    ],
  );
});

test('toggleItem unticking a worktree unticks and disables its branch', () => {
  const items = toggleItem(itemsFrom(), 'worktree:/fixtures/squashed', false);

  assert.deepEqual(
    ['worktree:/fixtures/squashed', 'branch:refs/heads/squashed'].map((id) => {
      const { ticked, enabled, reason } = itemOf(items, id);
      return { ticked, enabled, reason };
    }),
    [
      { ticked: false, enabled: true, reason: null },
      { ticked: false, enabled: false, reason: 'Removed only with squashed' },
    ],
  );
});

test('toggleItem ticking a worktree again enables its branch with its section\'s tick', () => {
  const unticked = toggleItem(itemsFrom(), 'worktree:/fixtures/squashed', false);
  const ticked = toggleItem(unticked, 'worktree:/fixtures/squashed', true);
  const withSession = itemsFrom({ statuses: new Map([['/fixtures/squashed', session]]) });
  const sessionTicked = toggleItem(withSession, 'worktree:/fixtures/squashed', true);

  assert.deepEqual(
    [ticked, sessionTicked].map((items) => {
      const { ticked: tick, enabled, reason } = itemOf(items, 'branch:refs/heads/squashed');
      return { tick, enabled, reason };
    }),
    [
      { tick: true, enabled: true, reason: null },
      { tick: false, enabled: true, reason: null },
    ],
  );
});

test('toggleItem ticking a gone-upstream worktree enables its branch unticked, so the request removes only the worktree', () => {
  const none = itemsFrom().map((item) => ({ ...item, ticked: false }));
  const items = toggleItem(none, 'worktree:/fixtures/z', true);
  const { ticked, enabled, reason } = itemOf(items, 'branch:refs/heads/z');

  assert.deepEqual({ branch: { ticked, enabled, reason }, request: cleanupRequest(items) }, {
    branch: { ticked: false, enabled: true, reason: null },
    request: { worktrees: [{ path: '/fixtures/z', head: zHead }], branches: [] },
  });
});

test('toggleItem ticks a branch and leaves the other items as they were', () => {
  const before = itemsFrom();
  const after = toggleItem(before, 'branch:refs/heads/abandoned', true);

  assert.deepEqual(
    after.map((item) => item.ticked),
    before.map((item) => item.ticked || item.id === 'branch:refs/heads/abandoned'),
  );
});

test('toggleItem leaves a disabled item as it is', () => {
  const items = itemsFrom({}, candidates, '/fixtures/squashed');

  assert.deepEqual(toggleItem(items, 'worktree:/fixtures/squashed', true), items);
});

test('cleanupRequest holds the ticked, enabled worktrees with their HEADs and branches with their tips', () => {
  const items = toggleItem(toggleItem(itemsFrom(), 'branch:refs/heads/b', false), 'worktree:/fixtures/squashed', false);

  assert.deepEqual(cleanupRequest(items), {
    worktrees: [{ path: '/fixtures/stale', head: staleHead }],
    branches: ['c', 'd', 'feature/a'].map((name) => ({ name: `refs/heads/${name}`, tip: tips[name] })),
  });
});

test('cleanupRequest leaves out disabled items even when ticked', () => {
  const items = itemsFrom().map((item) => (item.kind === 'branch' ? { ...item, enabled: false } : item));

  assert.deepEqual(cleanupRequest(items), {
    worktrees: [
      { path: '/fixtures/squashed', head: squashedTip },
      { path: '/fixtures/stale', head: staleHead },
    ],
    branches: [],
  });
});

test('cleanupResults reads removed worktrees and deleted branches with their tips, and sums them up', () => {
  const items = itemsFrom();
  const reply = {
    worktrees: [{ path: '/fixtures/stale', error: null }],
    branches: [
      { name: 'refs/heads/b', tip: tips.b, error: null },
      { name: 'refs/heads/c', tip: tips.c, error: null },
    ],
  };

  const { lines, summary, failure } = cleanupResults(items, reply, git);

  assert.deepEqual({ lines: [...lines], summary, failure }, {
    lines: [
      ['worktree:/fixtures/stale', { done: true, text: 'Removed' }],
      ['branch:refs/heads/b', { done: true, text: 'Deleted (was febaf12d)' }],
      ['branch:refs/heads/c', { done: true, text: 'Deleted (was b6d7e254)' }],
    ],
    summary: 'Removed 1 worktree and deleted 2 branches.',
    failure: false,
  });
});

test('cleanupResults shows a failed item\'s error and counts the failures', () => {
  const error = "fatal: '/fixtures/squashed' contains modified or untracked files, use --force to delete it";
  const reply = {
    worktrees: [
      { path: '/fixtures/squashed', error },
      { path: '/fixtures/stale', error: null },
    ],
    branches: [{ name: 'refs/heads/b', tip: tips.b, error: null }],
  };

  const { lines, summary, failure } = cleanupResults(itemsFrom(), reply, git);

  assert.deepEqual({ squashed: lines.get('worktree:/fixtures/squashed'), summary, failure }, {
    squashed: { done: false, text: error },
    summary: 'Removed 1 worktree and deleted 1 branch. 1 failed.',
    failure: true,
  });
});

test('cleanupResults leaves out the zero parts of the summary', () => {
  const items = itemsFrom();
  const branchesOnly = { worktrees: [], branches: [{ name: 'refs/heads/b', tip: tips.b, error: null }] };
  const worktreesOnly = {
    worktrees: [{ path: '/fixtures/squashed', error: null }, { path: '/fixtures/stale', error: null }],
    branches: [{ name: 'refs/heads/b', tip: tips.b, error: 'b no longer exists.' }],
  };
  const allFailed = { worktrees: [{ path: '/fixtures/stale', error: 'stale is locked.' }], branches: [] };

  assert.deepEqual(
    [branchesOnly, worktreesOnly, allFailed].map((reply) => cleanupResults(items, reply, git).summary),
    ['Deleted 1 branch.', 'Removed 2 worktrees. 1 failed.', '1 failed.'],
  );
});

test('cleanupButton counts the ticked items, and is disabled with none or while an action runs', () => {
  const items = itemsFrom();
  const one = itemsFrom().map((item) => ({ ...item, ticked: item.id === 'branch:refs/heads/b' }));
  const none = itemsFrom().map((item) => ({ ...item, ticked: false }));

  assert.deepEqual(
    [cleanupButton(items, null), cleanupButton(one, null), cleanupButton(none, null), cleanupButton(items, 'A fetch is running.')],
    [
      { label: 'Clean Up 7 Items', enabled: true, reason: null },
      { label: 'Clean Up 1 Item', enabled: true, reason: null },
      { label: 'Clean Up', enabled: false, reason: null },
      { label: 'Clean Up 7 Items', enabled: false, reason: 'A fetch is running.' },
    ],
  );
});

test('cleanupItems words the header, note, details and reasons in plain words', () => {
  const shown = cleanupItems(candidates, '/fixtures/squashed', {}, plain);
  const detailOf = (items, id) => itemOf(items, id).detail;

  assert.deepEqual(
    {
      header: cleanupItems(noBase, root, {}, plain).header,
      notes: [1, 3].map((unchecked) => cleanupItems({ ...candidates, unchecked }, root, {}, plain).note),
      details: ['worktree:/fixtures/stale', 'worktree:/fixtures/z', 'branch:refs/heads/b', 'branch:refs/heads/squashed'].map((id) => detailOf(shown.items, id)),
      shown: itemOf(shown.items, 'worktree:/fixtures/squashed').reason,
    },
    {
      header: "No main draft: there's no main or master draft, and the online copy names none",
      notes: [
        "1 older draft wasn't checked for being combined as a single version.",
        "3 older drafts weren't checked for being combined as a single version.",
      ],
      details: [
        'not on a draft · Folder missing',
        'z · Its online copy origin/z is gone · 1 version not combined into origin/main',
        'febaf12d · All its versions are combined into origin/main',
        'c85b346f · Its changes are in origin/main · Open in squashed: removed with it',
      ],
      shown: "Open in this window: open another draft's folder to remove it",
    },
  );
});

test('cleanupResults sums up in plain words', () => {
  const reply = {
    worktrees: [{ path: '/fixtures/squashed', error: null }, { path: '/fixtures/stale', error: null }],
    branches: [{ name: 'refs/heads/b', tip: tips.b, error: null }],
  };

  assert.equal(cleanupResults(itemsFrom(), reply, plain).summary, "Removed 2 drafts' folders and deleted 1 draft.");
});

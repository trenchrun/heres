import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  ACTIVITY_WINDOW, formatDuration, parseActivity, parseAgentStatus, plainStatus, statusSentence, toolbarStatus, trackStatuses, worktreeStatuses,
} from '../js/agent-status.js';
import { folderPlace } from '../js/drafts.js';
import { WORDS } from '../js/words.js';

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
const NOW = Date.parse('2026-12-03T14:30:00Z');
const UTC = { locale: 'en-US', timeZone: 'UTC' };
const git = WORDS.gitTerms;
const worktree = (path, { bare = false, prunable = false } = {}) => ({
  path,
  head: 'a'.repeat(40),
  branch: null,
  detached: true,
  bare,
  locked: null,
  prunable,
});
const listed = [worktree('/repo/main'), worktree('/repo/x'), worktree('/repo/y')];
const session = (path, state, sinceAgo, { atAgo = sinceAgo, task = null } = {}) => ({
  worktree: path,
  state,
  since: NOW - sinceAgo,
  at: NOW - atAgo,
  task,
});
const status = (state, sinceAgo, { atAgo = sinceAgo, task = null, count = 1 } = {}) => ({
  state,
  since: NOW - sinceAgo,
  at: NOW - atAgo,
  task,
  count,
});
const reply = (sessions) => ({ sessions });
const valid = { worktree: '/repo/x', state: 'needsYou', since: '2026-12-03T14:03:22Z', at: '2026-12-03T14:05:01Z', task: 'agent-status step 2/4: Routing' };

test('parseAgentStatus returns each session with its times in milliseconds', () => {
  assert.deepEqual(parseAgentStatus(reply([valid, { ...valid, worktree: '/repo/y', state: 'idle', task: null }])), [
    { worktree: '/repo/x', state: 'needsYou', since: Date.parse('2026-12-03T14:03:22Z'), at: Date.parse('2026-12-03T14:05:01Z'), task: valid.task },
    { worktree: '/repo/y', state: 'idle', since: Date.parse('2026-12-03T14:03:22Z'), at: Date.parse('2026-12-03T14:05:01Z'), task: null },
  ]);
});

test('parseAgentStatus accepts no sessions', () => {
  assert.deepEqual(parseAgentStatus(reply([])), []);
});

test('parseAgentStatus accepts each state', () => {
  const states = ['idle', 'working', 'needsYou', 'done'];

  assert.deepEqual(parseAgentStatus(reply(states.map((state) => ({ ...valid, state })))).map((parsed) => parsed.state), states);
});

for (const [name, data, message] of [
  ['a reply that is not an object', null, /parseAgentStatus: expected the reply to be an object, got null/],
  ['an array reply', [], /parseAgentStatus: expected the reply to be an object/],
  ['a reply without sessions', {}, /parseAgentStatus: expected sessions to be an array, got undefined/],
  ['sessions that are not an array', reply({}), /parseAgentStatus: expected sessions to be an array/],
  ['a session that is not an object', reply(['x']), /parseAgentStatus: expected sessions\[0\] to be an object, got "x"/],
  ['a worktree that is not a path', reply([valid, { ...valid, worktree: 3 }]), /parseAgentStatus: expected sessions\[1\]\.worktree to be a path, got 3/],
  ['an unknown state', reply([{ ...valid, state: 'asleep' }]), /expected sessions\[0\]\.state to be idle, working, needsYou or done, got "asleep"/],
  ['a since that is not an ISO time', reply([{ ...valid, since: '3 Dec 2026' }]), /expected sessions\[0\]\.since to be an ISO 8601 UTC time, got "3 Dec 2026"/],
  ['an at with an offset', reply([{ ...valid, at: '2026-12-03T14:05:01+01:00' }]), /expected sessions\[0\]\.at to be an ISO 8601 UTC time/],
  ['an at that is not a date', reply([{ ...valid, at: '2026-13-03T14:05:01Z' }]), /expected sessions\[0\]\.at to be an ISO 8601 UTC time/],
  ['a task that is a number', reply([{ ...valid, task: 7 }]), /expected sessions\[0\]\.task to be a string or null, got 7/],
  ['a missing task', reply([{ ...valid, task: undefined }]), /expected sessions\[0\]\.task to be a string or null, got undefined/],
]) {
  test(`parseAgentStatus rejects ${name}, naming the field`, () => {
    assert.throws(() => parseAgentStatus(data), message);
  });
}

test('worktreeStatuses gives each worktree its most urgent session: needs you, then working, done and idle', () => {
  const sessions = [
    session('/repo/main', 'idle', 1 * MINUTE),
    session('/repo/main', 'done', 2 * MINUTE),
    session('/repo/x', 'done', 1 * MINUTE),
    session('/repo/x', 'working', 9 * MINUTE),
    session('/repo/y', 'working', 1 * MINUTE),
    session('/repo/y', 'needsYou', 9 * MINUTE),
  ];

  assert.deepEqual(
    [...worktreeStatuses(sessions, listed)].map(([path, { state }]) => [path, state]),
    [['/repo/main', 'done'], ['/repo/x', 'working'], ['/repo/y', 'needsYou']],
  );
});

test('worktreeStatuses picks the latest since between sessions in the same state, and counts the worktree\'s sessions', () => {
  const sessions = [
    session('/repo/x', 'needsYou', 9 * MINUTE, { task: 'older' }),
    session('/repo/x', 'needsYou', 2 * MINUTE, { atAgo: MINUTE, task: 'newer' }),
    session('/repo/x', 'idle', 0),
  ];

  assert.deepEqual(worktreeStatuses(sessions, listed).get('/repo/x'), status('needsYou', 2 * MINUTE, { atAgo: MINUTE, task: 'newer', count: 3 }));
});

test('worktreeStatuses ignores the sessions of unlisted, bare and prunable worktrees', () => {
  const worktrees = [worktree('/repo.git', { bare: true }), worktree('/repo/main'), worktree('/repo/stale', { prunable: true })];
  const sessions = ['/repo.git', '/repo/stale', '/elsewhere', '/repo/main'].map((path) => session(path, 'working', MINUTE));

  assert.deepEqual([...worktreeStatuses(sessions, worktrees).keys()], ['/repo/main']);
});

test('worktreeStatuses keys the worktrees in list order', () => {
  const sessions = [session('/repo/y', 'idle', MINUTE), session('/repo/main', 'idle', MINUTE)];

  assert.deepEqual([...worktreeStatuses(sessions, listed).keys()], ['/repo/main', '/repo/y']);
});

test('formatDuration shows now under a minute, then whole minutes, hours and days rounded down', () => {
  assert.deepEqual(
    [59_999, MINUTE, HOUR - 1, HOUR, DAY - 1, DAY, -5000].map(formatDuration),
    ['now', '1 min', '59 min', '1 h', '23 h', '1 d', 'now'],
  );
});

const statuses = (entries) => new Map(entries);

test('toolbarStatus shows the shown worktree\'s state and how long it has been in it, with the task and times in the tooltip', () => {
  const shown = statuses([['/repo/main', status('needsYou', 25 * MINUTE, { atAgo: MINUTE, task: 'agent-status step 2/4: Routing' })]]);

  assert.deepEqual(toolbarStatus(shown, '/repo/main', NOW, UTC, git), {
    hidden: false,
    state: 'needsYou',
    text: 'Needs you · 25 min',
    title: 'agent-status step 2/4: Routing\nSince today 14:05, last activity today 14:29',
  });
});

test('toolbarStatus names each state', () => {
  const texts = ['working', 'done', 'idle'].map((state) => toolbarStatus(statuses([['/repo/main', status(state, 0)]]), '/repo/main', NOW, UTC, git).text);

  assert.deepEqual(texts, ['Working · now', 'Done · now', 'Idle · now']);
});

test('toolbarStatus leaves the task out of the tooltip without one, and names earlier days as the log does', () => {
  const shown = statuses([['/repo/main', status('done', 20 * HOUR, { atAgo: 19 * HOUR })]]);

  assert.equal(toolbarStatus(shown, '/repo/main', NOW, UTC, git).title, 'Since yesterday 18:30, last activity yesterday 19:30');
});

test('toolbarStatus counts several sessions in the tooltip', () => {
  const shown = statuses([['/repo/main', status('working', HOUR, { count: 3 })]]);

  assert.equal(toolbarStatus(shown, '/repo/main', NOW, UTC, git).title, 'Since today 13:30, last activity today 13:30\n3 sessions');
});

test('toolbarStatus appends the one other worktree that needs you, which the tooltip names', () => {
  const shown = statuses([
    ['/repo/main', status('working', 4 * MINUTE)],
    ['/repo/x', status('needsYou', 2 * MINUTE)],
    ['/repo/y', status('done', 2 * MINUTE)],
  ]);

  assert.deepEqual(toolbarStatus(shown, '/repo/main', NOW, UTC, git), {
    hidden: false,
    state: 'working',
    text: 'Working · 4 min · 1 other worktree needs you',
    title: 'Since today 14:26, last activity today 14:26\nNeeds you: x',
  });
});

test('toolbarStatus appends how many other worktrees need you, naming each in the tooltip', () => {
  const shown = statuses([
    ['/repo/main', status('needsYou', 4 * MINUTE, { count: 2 })],
    ['/repo/x', status('needsYou', 2 * MINUTE)],
    ['/repo/y', status('needsYou', 2 * MINUTE)],
  ]);

  assert.deepEqual(toolbarStatus(shown, '/repo/main', NOW, UTC, git), {
    hidden: false,
    state: 'needsYou',
    text: 'Needs you · 4 min · 2 other worktrees need you',
    title: 'Since today 14:26, last activity today 14:26\n2 sessions\nNeeds you: x, y',
  });
});

test('toolbarStatus without a session in the shown worktree counts the one other worktree that needs you', () => {
  const shown = statuses([['/repo/x', status('needsYou', 2 * MINUTE)], ['/repo/y', status('working', 2 * MINUTE)]]);

  assert.deepEqual(toolbarStatus(shown, '/repo/main', NOW, UTC, git), {
    hidden: false,
    state: 'needsYou',
    text: '1 worktree needs you',
    title: 'Needs you: x',
  });
});

test('toolbarStatus without a session in the shown worktree counts the other worktrees that need you', () => {
  const shown = statuses([['/repo/x', status('needsYou', 2 * MINUTE)], ['/repo/y', status('needsYou', 4 * MINUTE)]]);

  assert.deepEqual(toolbarStatus(shown, '/repo/main', NOW, UTC, git), {
    hidden: false,
    state: 'needsYou',
    text: '2 worktrees need you',
    title: 'Needs you: x, y',
  });
});

test('toolbarStatus is hidden without a session in the shown worktree and none needing you elsewhere', () => {
  const others = statuses([['/repo/x', status('working', MINUTE)], ['/repo/y', status('done', MINUTE)]]);

  const shown = [others, new Map()].map((each) => toolbarStatus(each, '/repo/main', NOW, UTC, git));

  assert.deepEqual(shown, [
    { hidden: true, state: null, text: '', title: '' },
    { hidden: true, state: null, text: '', title: '' },
  ]);
});

test('toolbarStatus counts the other drafts that need you in plain words', () => {
  const plain = (shown) => toolbarStatus(statuses(shown), '/repo/main', NOW, UTC, WORDS.plainWords).text;
  const needing = [['/repo/x', status('needsYou', 2 * MINUTE)], ['/repo/y', status('needsYou', 2 * MINUTE)]];

  assert.deepEqual(
    [plain([['/repo/main', status('needsYou', 4 * MINUTE)], ...needing]), plain(needing.slice(0, 1)), plain(needing)],
    ['Needs you · 4 min · 2 other drafts need you', '1 draft needs you', '2 drafts need you'],
  );
});

const plainWords = WORDS.plainWords;
const folders = [
  { path: '/repo/main', branch: 'refs/heads/main', main: true },
  { path: '/repo/x', branch: 'refs/heads/worktree-new-pricing-page', main: false },
  { path: '/repo/y', branch: null, main: false },
];
const placesIn = (words) => new Map(folders.map((folder) => [folder.path, folderPlace(folder, words)]));
const places = placesIn(plainWords);
const plainOf = (entries, root = '/repo/main', words = plainWords) => plainStatus(statuses(entries), root, placesIn(words), NOW, words, UTC);

test('statusSentence words each state with Claude as the agent', () => {
  assert.deepEqual(
    ['working', 'needsYou', 'done', 'idle'].map((state) => statusSentence(state, 'website', plainWords)),
    ['Claude is working on website', 'Claude needs you in website', 'Claude is done in website', 'Claude is waiting in website'],
  );
});

test('plainStatus shows the shown folder\'s sentence in its state, with the task and times in the tooltip', () => {
  const shown = [['/repo/main', status('working', 25 * MINUTE, { atAgo: MINUTE, task: 'Build the pricing page' })]];

  assert.deepEqual(plainOf(shown), {
    hidden: false,
    state: 'working',
    text: 'Claude is working on main',
    title: 'Build the pricing page\nSince today 14:05, last activity today 14:29',
  });
});

test('plainStatus words each state of the shown folder', () => {
  const shown = ['needsYou', 'done', 'idle'].map((state) => plainOf([['/repo/main', status(state, 0)]]));

  assert.deepEqual(shown.map(({ state, text }) => [state, text]), [
    ['needsYou', 'Claude needs you in main'],
    ['done', 'Claude is done in main'],
    ['idle', 'Claude is waiting in main'],
  ]);
});

test('plainStatus names a draft\'s folder by the draft', () => {
  assert.equal(plainOf([['/repo/x', status('working', 0)]], '/repo/x').text, 'Claude is working on Draft: new pricing page');
});

test('plainStatus adds the one other folder that needs you, as a sentence in the tooltip', () => {
  const shown = [
    ['/repo/main', status('working', 4 * MINUTE)],
    ['/repo/x', status('needsYou', 2 * MINUTE)],
    ['/repo/y', status('done', 2 * MINUTE)],
  ];

  assert.deepEqual(plainOf(shown), {
    hidden: false,
    state: 'working',
    text: 'Claude is working on main · 1 other folder needs you',
    title: 'Since today 14:26, last activity today 14:26\nClaude needs you in Draft: new pricing page',
  });
});

test('plainStatus counts the other folders that need you, and the shown folder\'s sessions in the tooltip', () => {
  const shown = [
    ['/repo/main', status('needsYou', 4 * MINUTE, { count: 2, task: 'Fix the footer' })],
    ['/repo/x', status('needsYou', 2 * MINUTE)],
    ['/repo/y', status('needsYou', 2 * MINUTE)],
  ];

  assert.deepEqual(plainOf(shown), {
    hidden: false,
    state: 'needsYou',
    text: 'Claude needs you in main · 2 other folders need you',
    title: [
      'Fix the footer',
      'Since today 14:26, last activity today 14:26',
      '2 sessions',
      'Claude needs you in Draft: new pricing page',
      'Claude needs you in Draft: y',
    ].join('\n'),
  });
});

test('plainStatus without a session in the shown folder names the one other folder that needs you', () => {
  const shown = [['/repo/x', status('needsYou', 2 * MINUTE)], ['/repo/y', status('working', 2 * MINUTE)]];

  assert.deepEqual(plainOf(shown), {
    hidden: false,
    state: 'needsYou',
    text: 'Claude needs you in Draft: new pricing page',
    title: 'Claude needs you in Draft: new pricing page',
  });
});

test('plainStatus without a session in the shown folder counts the other folders that need you, each in the tooltip', () => {
  const shown = [['/repo/x', status('needsYou', 2 * MINUTE)], ['/repo/y', status('needsYou', 4 * MINUTE)]];

  assert.deepEqual(plainOf(shown), {
    hidden: false,
    state: 'needsYou',
    text: 'Claude needs you in 2 folders',
    title: 'Claude needs you in Draft: new pricing page\nClaude needs you in Draft: y',
  });
});

test('plainStatus is hidden without a session in the shown folder and none needing you elsewhere', () => {
  const others = [['/repo/x', status('working', MINUTE)], ['/repo/y', status('done', MINUTE)]];

  assert.deepEqual([plainOf(others), plainOf([])], [
    { hidden: true, state: null, text: '', title: '' },
    { hidden: true, state: null, text: '', title: '' },
  ]);
});

test('plainStatus in git terms names drafts by their branches and folders, and keeps the rest of its words', () => {
  const shown = [
    ['/repo/main', status('done', 0)],
    ['/repo/x', status('needsYou', 0)],
    ['/repo/y', status('needsYou', 0)],
  ];

  assert.deepEqual(plainOf(shown, '/repo/main', git), {
    hidden: false,
    state: 'done',
    text: 'Claude is done in main · 2 other folders need you',
    title: 'Since today 14:30, last activity today 14:30\nClaude needs you in worktree-new-pricing-page\nClaude needs you in y (detached)',
  });
});

const activityOf = (agoMs, entries = [], root = '/repo/main', words = plainWords) =>
  plainStatus(statuses(entries), root, placesIn(words), NOW, words, { ...UTC, lastActivity: agoMs === null ? null : (NOW - agoMs) / 1000 });

test('plainStatus without a session says when the shown folder last changed, with its date in the tooltip', () => {
  assert.deepEqual(activityOf(2 * MINUTE), { hidden: false, state: 'activity', text: 'main changed 2 min ago', title: 'Last change: Today 14:28' });
});

test('plainStatus says the shown folder changed just now under a minute, and counts minutes up to the hour', () => {
  assert.deepEqual([0, 59 * 1000, 59 * MINUTE].map((ago) => activityOf(ago).text), [
    'main changed just now',
    'main changed just now',
    'main changed 59 min ago',
  ]);
});

test('plainStatus has no activity sentence for a change an hour old or older, or without one', () => {
  const hidden = { hidden: true, state: null, text: '', title: '' };

  assert.deepEqual([activityOf(61 * MINUTE), activityOf(ACTIVITY_WINDOW), activityOf(null)], [hidden, hidden, hidden]);
});

test('plainStatus names a draft\'s folder by the draft in the activity sentence', () => {
  assert.equal(activityOf(2 * MINUTE, [], '/repo/x').text, 'Draft: new pricing page changed 2 min ago');
});

test('plainStatus shows the shown folder\'s session instead of its activity', () => {
  assert.equal(activityOf(2 * MINUTE, [['/repo/main', status('working', 0)]]).text, 'Claude is working on main');
});

test('plainStatus adds the other folders that need you after the activity sentence', () => {
  const others = [['/repo/x', status('needsYou', MINUTE)], ['/repo/y', status('working', MINUTE)]];

  assert.deepEqual(activityOf(2 * MINUTE, others), {
    hidden: false,
    state: 'activity',
    text: 'main changed 2 min ago · 1 other folder needs you',
    title: 'Last change: Today 14:28\nClaude needs you in Draft: new pricing page',
  });
});

test('plainStatus without a session or recent activity still names the other folder that needs you', () => {
  assert.equal(activityOf(2 * HOUR, [['/repo/x', status('needsYou', MINUTE)]]).text, 'Claude needs you in Draft: new pricing page');
});

test('plainStatus words the activity sentence alike in git terms', () => {
  assert.equal(activityOf(2 * MINUTE, [], '/repo/x', git).text, 'worktree-new-pricing-page changed 2 min ago');
});

test('parseActivity returns the last activity in seconds, or null', () => {
  assert.deepEqual([parseActivity({ lastActivity: 1_765_000_000 }), parseActivity({ lastActivity: null })], [1_765_000_000, null]);
});

test('parseActivity rejects a reply without a number or null, naming what it expected', () => {
  for (const data of [null, {}, { lastActivity: '1765000000' }, { lastActivity: 1.5 }]) {
    assert.throws(() => parseActivity(data), /parseActivity: expected .* to be/);
  }
});

test('trackStatuses gives each folder\'s track its sentence and state', () => {
  const tracks = new Map([['/repo/main', 'main'], ['/repo/x', 'draft:refs/heads/worktree-new-pricing-page'], ['/repo/y', 'worktree:/repo/y']]);
  const shown = statuses([['/repo/main', status('done', 0)], ['/repo/x', status('working', 0)]]);

  assert.deepEqual(trackStatuses(shown, tracks, places, plainWords), new Map([
    ['main', { state: 'done', text: 'Claude is done in main' }],
    ['draft:refs/heads/worktree-new-pricing-page', { state: 'working', text: 'Claude is working on Draft: new pricing page' }],
  ]));
});

test('trackStatuses shows the most urgent of the folders on one track, the first listed between equals', () => {
  const tracks = new Map([['/repo/main', 'main'], ['/repo/x', 'main'], ['/repo/y', 'main']]);
  const urgent = statuses([['/repo/main', status('working', 0)], ['/repo/x', status('needsYou', 0)], ['/repo/y', status('needsYou', 0)]]);
  const equal = statuses([['/repo/main', status('done', 0)], ['/repo/x', status('done', 0)]]);

  assert.deepEqual(
    [trackStatuses(urgent, tracks, places, plainWords).get('main'), trackStatuses(equal, tracks, places, plainWords).get('main')],
    [{ state: 'needsYou', text: 'Claude needs you in Draft: new pricing page' }, { state: 'done', text: 'Claude is done in main' }],
  );
});

test('trackStatuses leaves out a folder without a track', () => {
  const shown = statuses([['/repo/x', status('working', 0)]]);

  assert.deepEqual(trackStatuses(shown, new Map([['/repo/main', 'main']]), places, plainWords), new Map());
});

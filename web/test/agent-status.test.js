import { test } from 'node:test';
import assert from 'node:assert/strict';
import { formatDuration, parseAgentStatus, toolbarStatus, worktreeStatuses } from '../js/agent-status.js';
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

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { destinations, sendLabel, sendNotice, sessionOf, versionsToRead } from '../js/cloud-sessions.js';
import { WORDS } from '../js/words.js';

const CLAUDE = 'noreply@anthropic.com';
const FIRST = 'session_014DiPZWDErWTsTEXjP4TV2P';
const SECOND = 'session_01AbCdEfGh';
const line = (session) => `Claude-Session: https://claude.ai/code/${session}`;
const made = (message, authorEmail = CLAUDE) => sessionOf({ authorEmail, message });

const draft = (key, commit, fields = {}) => ({ key, number: null, commit, file: 'index.html', text: 'Fix this.', reply: null, ...fields });
const sent = (key, commit) => draft(key, commit, { number: key });
const uncommitted = (key, fields = {}) => draft(key, undefined, { uncommitted: true, ...fields });
const review = (...comments) => ({ id: 'A1B2C3D4-0000-4000-8000-000000000001', comments, nextKey: 100 });
const sessions = new Map([['A', FIRST], ['B', SECOND], ['C', FIRST], ['L', null]]);
const routed = (comments, options = {}) =>
  destinations(review(...comments), { sessions, finished: new Set(), refused: new Set(), on: true, ...options });

const CLOUD_MESSAGE = `Revise public-release: product README and docs, CI, contributor rules, ruleset

Plans stay public as design records and the backlog is deleted. The README
becomes a product page with the reference in docs/; CI and contributor files
land before publishing; the public repo sends every change through a pull
request; the release and Homebrew step follows the plugin.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_014DiPZWDErWTsTEXjP4TV2P`;

test('sessionOf reads the session of a cloud session\'s commit', () => {
  assert.equal(made(CLOUD_MESSAGE), FIRST);
});

test('sessionOf is null for a local session\'s commit, which the user is the author of', () => {
  assert.equal(made(CLOUD_MESSAGE, 'ana@example.com'), null);
});

for (const [name, message, session] of [
  ['the last of two lines', `Fix\n\n${line(FIRST)}\n${line(SECOND)}`, SECOND],
  ['a line before other trailers', `Fix\n\n${line(FIRST)}\nCo-Authored-By: Claude <${CLAUDE}>`, FIRST],
  ['a key in other case', `Fix\n\nclaude-session: https://claude.ai/code/${FIRST}`, FIRST],
  ['an address with a query and spaces after it', `Fix\n\n${line(FIRST)}?tab=diff  \r`, FIRST],
  ['no line', 'Fix the opening hours', null],
  ['an address with text after it', `Fix\n\n${line(FIRST)} is where this was made`, null],
  ['a line that only mentions the key', `Fix\n\nSee ${line(FIRST)}`, null],
  ['another key', `Fix\n\nSession: https://claude.ai/code/${FIRST}`, null],
  ['another host', `Fix\n\nClaude-Session: https://claude.ai.example.com/code/${FIRST}`, null],
  ['an id of 9 characters', `Fix\n\n${line('session_123456789')}`, null],
  ['an id of 65 characters', `Fix\n\n${line(`session_${'a'.repeat(65)}`)}`, null],
  ['an id with another character', `Fix\n\n${line('session_01AbCdEf-Gh')}`, null],
  ['a malformed id after a valid one', `Fix\n\n${line(FIRST)}\n${line('session_1')}`, null],
]) {
  test(`sessionOf with ${name} is ${session === null ? 'null' : 'its session'}`, () => {
    assert.equal(made(message), session);
  });
}

test('sessionOf ignores the case of the author\'s email', () => {
  assert.equal(made(line(FIRST), 'NoReply@Anthropic.com'), FIRST);
});

test('versionsToRead lists the drafts\' versions not read yet, each once, a range by its newer one', () => {
  const current = review(sent(1, 'X'), draft(2, 'L'), draft(3, 'D'), draft(4, 'D'), draft(5, 'E', { base: 'F' }), uncommitted(6, { base: 'G' }));

  assert.deepEqual(versionsToRead(current, sessions), ['D', 'E']);
});

test('versionsToRead has nothing to read without a review', () => {
  assert.deepEqual(versionsToRead(null, sessions), []);
});

test('destinations gives a session the drafts on its versions, a range by its newer one, and agents on this Mac the rest', () => {
  const comments = [uncommitted(1), draft(2, 'A'), draft(3, 'L'), draft(4, 'C', { base: 'L' }), uncommitted(5, { base: 'A' }), draft(6, 'L', { base: 'A' })];

  assert.deepEqual(routed(comments), [{ session: FIRST, keys: [2, 4] }, { session: null, keys: [1, 3, 5, 6] }]);
});

test('destinations orders two sessions by their first draft, before agents on this Mac', () => {
  assert.deepEqual(routed([draft(4, 'A'), uncommitted(1), draft(3, 'C'), draft(2, 'B')]), [
    { session: SECOND, keys: [2] }, { session: FIRST, keys: [3, 4] }, { session: null, keys: [1] },
  ]);
});

for (const [name, options] of [
  ['on a finished version', { finished: new Set(['A']) }],
  ['for a refused session', { refused: new Set([FIRST]) }],
  ['with the switch off', { on: false }],
]) {
  test(`destinations gives a draft ${name} to agents on this Mac`, () => {
    assert.deepEqual(routed([draft(1, 'A')], options), [{ session: null, keys: [1] }]);
  });
}

test('destinations leaves out the sent comments, and has none without drafts', () => {
  assert.deepEqual([routed([sent(1, 'A')]), destinations(null, { sessions, finished: new Set(), refused: new Set(), on: true })], [[], []]);
});

const { plainWords: plain, gitTerms: git } = WORDS;
const goesTo = (session, count) => ({ session, keys: Array.from({ length: count }, (_, index) => index + 1) });

for (const [name, groups, words, text, title] of [
  ['without drafts', [], plain, 'Send Review', ''],
  ['for one comment to agents on this Mac', [goesTo(null, 1)], plain, 'Send 1 comment', ''],
  ['for agents on this Mac', [goesTo(null, 2)], git, 'Send 2 comments', ''],
  ['for one session', [goesTo(FIRST, 2)], plain, 'Send 2 comments to Claude (cloud)', ''],
  ['for one comment to a session', [goesTo(FIRST, 1)], plain, 'Send 1 comment to Claude (cloud)', ''],
  ['for one session in git terms', [goesTo(FIRST, 2)], git, 'Send 2 comments to Cloud Session', ''],
  ['for a session and agents on this Mac', [goesTo(FIRST, 2), goesTo(null, 1)], plain, 'Send 3 comments', '2 to Claude (cloud), 1 to agents on this Mac'],
  ['for the same in git terms', [goesTo(FIRST, 2), goesTo(null, 1)], git, 'Send 3 comments', '2 to Claude (cloud), 1 to agents on this Mac'],
  ['for two sessions', [goesTo(FIRST, 2), goesTo(SECOND, 1)], plain, 'Send 3 comments', '2 to Claude (cloud), 1 to Claude (cloud)'],
]) {
  test(`sendLabel ${name} reads "${text}"`, () => {
    assert.deepEqual(sendLabel(groups, words), { text, title });
  });
}

const went = (session, count, fields = {}) => ({ session, count, error: null, screenshots: false, unstored: null, ...fields });
const SENT = 'Sent 2 comments to Claude (cloud). Get latest shows its changes once Claude has pushed them.';

for (const [name, results, expected] of [
  ['to a session', [went(FIRST, 2)], { text: SENT, failure: false, action: 'openSession', session: FIRST }],
  [
    'to a session without the screenshots',
    [went(FIRST, 2, { screenshots: true })],
    { text: `${SENT} Screenshots weren't sent.`, failure: false, action: 'openSession', session: FIRST },
  ],
  [
    'to agents on this Mac',
    [went(null, 2)],
    { text: 'Comments sent. Tell Claude: “Check my Heres comments”', failure: false, action: 'copySentence', session: null },
  ],
  [
    'to a session and agents on this Mac',
    [went(FIRST, 2), went(null, 1)],
    { text: `${SENT} 1 comment went to agents on this Mac.`, failure: false, action: 'openSession', session: FIRST },
  ],
  ['to two sessions', [went(SECOND, 1), went(FIRST, 1)], { text: SENT, failure: false, action: 'openSession', session: SECOND }],
  [
    'that a session failed to take',
    [went(FIRST, 2, { error: 'You are signed out.' })],
    { text: "Your comments couldn't be sent to Claude (cloud): You are signed out.", failure: true, action: null, session: null },
  ],
  [
    'that agents on this Mac got after a session failed',
    [went(FIRST, 2, { error: 'You are signed out.' }), went(null, 1)],
    {
      text: "1 comment went to agents on this Mac. Your comments couldn't be sent to Claude (cloud): You are signed out.",
      failure: true, action: null, session: null,
    },
  ],
  [
    'that failed for agents on this Mac alone',
    [went(null, 2, { error: 'The disk is full.' })],
    { text: "Your review couldn't be sent: The disk is full.", failure: true, action: null, session: null },
  ],
  [
    'that failed for agents on this Mac after a session took its own',
    [went(FIRST, 2), went(null, 1, { error: 'The disk is full.' })],
    {
      text: `${SENT} Your other comments couldn't be sent to agents on this Mac: The disk is full.`,
      failure: true, action: 'openSession', session: FIRST,
    },
  ],
  [
    'that two sessions failed to take for the same reason',
    [went(FIRST, 1, { error: 'You are signed out.' }), went(SECOND, 1, { error: 'You are signed out.' })],
    { text: "Your comments couldn't be sent to Claude (cloud): You are signed out.", failure: true, action: null, session: null },
  ],
  [
    'to a session that could not be stored',
    [went(FIRST, 2, { unstored: 'The disk is full.' })],
    {
      text: `${SENT} Heres couldn't save where they went, so agents on this Mac may still read them: The disk is full.`,
      failure: true, action: 'openSession', session: FIRST,
    },
  ],
]) {
  test(`sendNotice tells of a review ${name}`, () => {
    assert.deepEqual(sendNotice(results, plain), expected);
  });
}

test('sendNotice in git terms says that Fetch shows the session\'s commits', () => {
  assert.equal(
    sendNotice([went(FIRST, 1)], git).text,
    'Sent 1 comment to Claude (cloud). Fetch shows its commits once Claude has pushed them.',
  );
});

test('sendNotice has nothing to tell when nothing was sent', () => {
  assert.equal(sendNotice([], plain), null);
});

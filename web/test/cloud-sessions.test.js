import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  afterFailure, deliveries, delivery, destinations, sendLabel, sendNotice, sessionOf, versionsToRead, withDelivery,
} from '../js/cloud-sessions.js';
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

const pictured = { picture: { path: '/s/1.png', rect: null } };

for (const [name, comments, found, expected] of [
  ['with a claude command', [draft(1, 'A'), draft(2, 'A')], true, 'send'],
  ['with a claude command and an automatic screenshot', [draft(1, 'A', { screenshot: '/s/1.png' })], true, 'send'],
  ['with a picture the user added to one', [draft(1, 'A'), draft(2, 'A', pictured)], true, 'copy'],
  ['without a claude command', [draft(1, 'A')], false, 'copy'],
]) {
  test(`delivery of comments ${name} is to ${expected}`, () => {
    assert.equal(delivery(comments, { found }), expected);
  });
}

for (const [code, expected] of [
  ['cloudSessionGone', 'refuse'],
  ['cloudSendUnknown', 'check'],
  ['claudeNotFound', 'copy'],
  ['cloudSendFailed', 'copy'],
  ['invalidRequest', 'copy'],
]) {
  test(`afterFailure of ${code} is to ${expected}`, () => {
    assert.equal(afterFailure(code), expected);
  });
}

test('withDelivery copies for a session whose own drafts need it, and always sends to agents on this Mac', () => {
  const current = review(draft(1, 'A'), draft(2, 'B', pictured), uncommitted(3, pictured));
  const groups = [{ session: FIRST, keys: [1] }, { session: SECOND, keys: [2] }, { session: null, keys: [3] }];

  assert.deepEqual(withDelivery(groups, current, { found: true }).map(({ by }) => by), ['send', 'copy', 'send']);
  assert.deepEqual(withDelivery(groups, current, { found: false }).map(({ by }) => by), ['copy', 'copy', 'send']);
});

const [toFirst, toSecond, toLocal] = [goesTo(FIRST, 2), goesTo(SECOND, 1), goesTo(null, 1)];
const by = (way, group) => ({ ...group, by: way });

for (const [name, groups, steps, waits] of [
  ['sends before it copies', [by('copy', toFirst), by('send', toSecond), by('send', toLocal)], [toSecond, toLocal, toFirst], false],
  ['copies for the first of two sessions, and the other waits', [by('copy', toFirst), by('copy', toSecond), by('send', toLocal)], [toLocal, toFirst], true],
  ['keeps the order of what it sends', [by('send', toFirst), by('send', toSecond)], [toFirst, toSecond], false],
]) {
  test(`deliveries ${name}`, () => {
    const planned = deliveries(groups);

    assert.deepEqual(planned.steps.map(({ session }) => session), steps.map(({ session }) => session));
    assert.equal(planned.waits, waits);
  });
}

for (const [name, groups, text] of [
  ['for one session by copying', [by('copy', toFirst)], 'Copy and Open Session'],
  ['for one session by sending', [by('send', toFirst)], 'Send 2 comments to Claude (cloud)'],
  ['for a session by copying and agents on this Mac', [by('copy', toFirst), by('send', toLocal)], 'Send 3 comments'],
]) {
  test(`sendLabel ${name} reads "${text}"`, () => {
    assert.equal(sendLabel(groups, plain).text, text);
  });
}

const copied = (session, count, fields = {}) => went(session, count, { by: 'copy', noun: null, unopened: null, ...fields });
const failed = (session, then, error = 'Rate limited') => went(session, 1, { error, then });
const COPIED = 'Copied 2 comments. Paste them into the session that opened.';
const NOT_SENT = "Your comments couldn't be sent to Claude (cloud): Rate limited";

for (const [name, results, options, expected] of [
  ['copied for a session', [copied(FIRST, 2)], {}, { text: COPIED, failure: false, action: null, session: null }],
  [
    'copied with pictures, which its action copies',
    [copied(FIRST, 2, { noun: 'pictures' })], {},
    { text: COPIED, failure: false, action: 'copyAttachments', session: FIRST },
  ],
  [
    'copied for one of two sessions',
    [copied(FIRST, 2)], { waits: true },
    { text: `${COPIED} Send again for the next session.`, failure: false, action: null, session: null },
  ],
  [
    'sent to a session and copied for another',
    [went(FIRST, 2), copied(SECOND, 1)], {},
    { text: `${SENT} Copied 1 comment. Paste it into the session that opened.`, failure: false, action: 'openSession', session: FIRST },
  ],
  [
    'copied for a session that did not open',
    [copied(FIRST, 2, { unopened: 'No browser.' })], {},
    {
      text: "Copied 2 comments, but the session couldn't be opened: No browser. Open it on claude.ai and paste them there.",
      failure: true, action: null, session: null,
    },
  ],
  [
    'that could not be copied, with another session waiting',
    [copied(FIRST, 2, { error: 'The clipboard is busy.' })], { waits: true },
    { text: "Your comments couldn't be copied: The clipboard is busy.", failure: true, action: null, session: null },
  ],
  [
    'for a session that is gone',
    [failed(FIRST, 'refuse', `Session not found: ${FIRST}`)], {},
    {
      text: `Claude's session can't take your comments: Session not found: ${FIRST}. Send again to give them to agents on this Mac.`,
      failure: true, action: null, session: null,
    },
  ],
  [
    'that may have arrived',
    [failed(FIRST, 'check', 'Claude Code took too long, so the comments may have arrived.')], {},
    {
      text: 'Claude Code took too long, so the comments may have arrived. Check the session before you send again.',
      failure: true, action: 'openSession', session: FIRST,
    },
  ],
  ['that Claude Code could not send', [failed(FIRST, 'copy')], {}, { text: NOT_SENT, failure: true, action: 'copyAndOpen', session: FIRST }],
  [
    'that two sessions failed to take, with the first one\'s action',
    [failed(SECOND, 'copy'), failed(FIRST, 'check', 'It may have arrived.')], {},
    { text: `${NOT_SENT} It may have arrived. Check the session before you send again.`, failure: true, action: 'copyAndOpen', session: SECOND },
  ],
  [
    'that one session took and another did not, with the failure\'s action',
    [went(FIRST, 2), failed(SECOND, 'copy')], {},
    { text: `${SENT} ${NOT_SENT}`, failure: true, action: 'copyAndOpen', session: SECOND },
  ],
]) {
  test(`sendNotice tells of a review ${name}`, () => {
    assert.deepEqual(sendNotice(results, plain, options), expected);
  });
}

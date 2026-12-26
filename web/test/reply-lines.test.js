import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applyReplies } from '../js/review.js';
import { newReplies, parseCommitReplies, repliesParams, replyLines, reviewCode } from '../js/reply-lines.js';

const A = 'a'.repeat(40);
const B = 'b'.repeat(40);
const C = 'c'.repeat(64);
const reviewId = '1F3A8C52-0B7D-4E19-9A60-3C5D7E9F1A2B';
const review = { id: reviewId, nextKey: 3, comments: [1, 2].map((number) => ({ key: number, number, commit: A, text: 'Change it.', reply: null })) };

const reply = (number, text, code = '1f3a') => ({ code, number, text });
const commit = (hash, time, ...lines) => ({ hash, time, message: `Change it\n\n${lines.join('\n')}\n` });

test("reviewCode is the review id's first 4 characters in lowercase", () => {
  assert.equal(reviewCode(reviewId), '1f3a');
});

test('parseCommitReplies reads each commit in reply order, and none from an empty log', () => {
  const log = `${A}\x001700000060\x00Two\n\nHeres-Reply: 1f3a-1 Done\n\x00${C}\x001700000000\x00\x00`;
  assert.deepEqual(parseCommitReplies({ log }), [
    { hash: A, time: 1700000060, message: 'Two\n\nHeres-Reply: 1f3a-1 Done\n' },
    { hash: C, time: 1700000000, message: '' },
  ]);
  assert.deepEqual(parseCommitReplies({ log: '' }), []);
});

test('parseCommitReplies names what it expected in malformed output', () => {
  const cases = [
    [`${A}\x001700000000\x00Cut off`, /^Error: parseCommitReplies: expected output ending in NUL$/],
    [`${A}\x001700000000\x00`, /^Error: parseCommitReplies: expected groups of 3 NUL-separated fields, got 2 fields$/],
    ['abcd\x001700000000\x00m\x00', /^Error: parseCommitReplies: expected a full commit hash, got "abcd"$/],
    [`${A}\x00today\x00m\x00`, /^Error: parseCommitReplies: expected a Unix time in seconds for a{40}, got "today"$/],
  ];
  for (const [log, expected] of cases) assert.throws(() => parseCommitReplies({ log }), expected);
});

test('replyLines reads the lines at a line start in any case, with or without a space after the colon', () => {
  const message = 'Subject\n\nHeres-Reply: 1f3a-3 Made the heading friendlier\nheres-reply:1F3A-12\tMoved it \r\nHERES-REPLY: 2b4c-1 Another review\n';
  assert.deepEqual(replyLines(message).lines, [reply(3, 'Made the heading friendlier'), reply(12, 'Moved it'), reply(1, 'Another review', '2b4c')]);
});

test('replyLines joins the indented lines after a line with one space, up to a blank or unindented one', () => {
  const message = 'Subject\n\nHeres-Reply: 1f3a-1 Made the heading\n  friendlier and\n\tshorter\n \n  Indented text\n';
  assert.deepEqual(replyLines(message), { lines: [reply(1, 'Made the heading friendlier and shorter')], rest: 'Subject\n\n  Indented text' });
});

test('replyLines leaves in the message what is not a reply line', () => {
  for (const line of [
    'Heres-Reply: 1f3a-3',
    'Heres-Reply: 1f3a-3   ',
    'Heres-Reply: 1f3a-0 Zero',
    'Heres-Reply: 1f3a-1234567890 Ten digits',
    'Heres-Reply: 1f3-3 Three characters',
    'Heres-Reply: 1f3g-3 Not hexadecimal',
    'Heres-Reply: 1f3a 3 No dash',
    ' Heres-Reply: 1f3a-3 Indented',
    'See Heres-Reply: 1f3a-3 Later in a line',
  ]) {
    assert.deepEqual(replyLines(`Subject\n\n${line}\nMore\n`), { lines: [], rest: `Subject\n\n${line}\nMore` });
  }
});

test('replyLines takes a number of 9 digits', () => {
  assert.deepEqual(replyLines('Heres-Reply: 1f3a-999999999 Done').lines, [reply(999999999, 'Done')]);
});

test('replyLines cuts a text over 2,000 UTF-16 code units, continuations included, with "…" last', () => {
  const [whole] = replyLines(`Heres-Reply: 1f3a-1 ${'a'.repeat(2000)}`).lines;
  const [cut] = replyLines(`Heres-Reply: 1f3a-1 ${'a'.repeat(1998)}\n bcd`).lines;
  assert.equal(whole.text, 'a'.repeat(2000));
  assert.equal(cut.text, `${'a'.repeat(1998)} …`);
});

test("replyLines keeps a comment's last line, in its place, and another review's line with the same number", () => {
  const message = 'Subject\n\nHeres-Reply: 1f3a-1 First\nHeres-Reply: 1f3a-2 Two\nHeres-Reply: 2b4c-1 Other\nHeres-Reply: 1f3a-1 Last\n';
  assert.deepEqual(replyLines(message), { lines: [reply(2, 'Two'), reply(1, 'Other', '2b4c'), reply(1, 'Last')], rest: 'Subject' });
});

test("replyLines' rest keeps the other trailers, and no run of blank lines where lines were removed", () => {
  const cases = [
    ['Subject\n\nBody\n\nHeres-Reply: 1f3a-1 One\nCo-Authored-By: A <a@example.com>\n', 'Subject\n\nBody\n\nCo-Authored-By: A <a@example.com>'],
    ['Subject\n\nHeres-Reply: 1f3a-1 One\n\nCo-Authored-By: A <a@example.com>\n', 'Subject\n\nCo-Authored-By: A <a@example.com>'],
    ['Subject\n\n\nHeres-Reply: 1f3a-1 One\n\n\nHeres-Reply: 1f3a-2 Two\n\nBody\n', 'Subject\n\nBody'],
    ['Subject\nHeres-Reply: 1f3a-1 One\nBody\n', 'Subject\nBody'],
    ['Subject\n\n\nBody\n\nHeres-Reply: 1f3a-1 One\n', 'Subject\n\n\nBody'],
    ['Heres-Reply: 1f3a-1 One\n\nBody\n', 'Body'],
    ['Heres-Reply: 1f3a-1 One\n', ''],
    ['Subject\n\nBody\n\n\n', 'Subject\n\nBody'],
    ['', ''],
  ];
  for (const [message, rest] of cases) assert.equal(replyLines(message).rest, rest, JSON.stringify(message));
});

test("newReplies makes an addressed batch per commit with the review's lines, oldest commit first", () => {
  const commits = [
    commit(C, 300, 'Heres-Reply: 1f3a-1 Later'),
    commit(B, 200, 'Heres-Reply: 2b4c-1 Another review'),
    commit(A, 100, 'Heres-Reply: 1f3a-1 Earlier', 'Heres-Reply: 1f3a-2 Two', 'Heres-Reply: 2b4c-2 Another review'),
  ];
  assert.deepEqual(newReplies(review, commits, []), {
    batches: [
      { review: reviewId, replies: [{ comment: 1, text: 'Earlier', addressed: true }, { comment: 2, text: 'Two', addressed: true }] },
      { review: reviewId, replies: [{ comment: 1, text: 'Later', addressed: true }] },
    ],
    hashes: [A, C],
  });
});

test('newReplies takes the commit listed last first among commits of the same second', () => {
  const commits = [commit(B, 100, 'Heres-Reply: 1f3a-1 Child'), commit(A, 100, 'Heres-Reply: 1f3a-1 Parent')];
  assert.deepEqual(newReplies(review, commits, []).hashes, [A, B]);
});

test('newReplies leaves out the commits already applied', () => {
  const commits = [commit(B, 200, 'Heres-Reply: 1f3a-2 Two'), commit(A, 100, 'Heres-Reply: 1f3a-1 One')];
  const first = newReplies(review, commits, []);
  assert.deepEqual(newReplies(review, commits, [A]).hashes, [B]);
  assert.deepEqual(newReplies(review, commits, first.hashes), { batches: [], hashes: [] });
});

test("newReplies passes on a number the review hasn't sent, which applyReplies lists as unknown", () => {
  const { batches } = newReplies(review, [commit(A, 100, 'Heres-Reply: 1f3a-1 One', 'Heres-Reply: 1f3a-7 Seven')], []);
  const { applied, unknown, closed } = applyReplies(review, batches[0]);
  assert.deepEqual({ applied, unknown, closed }, { applied: [1], unknown: [7], closed: false });
});

test('repliesParams asks from a day before the first comment was numbered, while a sent comment has no reply', () => {
  const [first, second] = review.comments;
  const answered = { ...first, reply: { text: 'Done', addressed: true } };
  const at = (comments) => repliesParams({ ...review, numberedAt: 1700000000999, comments });

  assert.deepEqual(at([answered, second]), { code: '1f3a', since: 1699913600 });
  assert.equal(at([answered]), null);
  assert.equal(repliesParams({ ...review, comments: [{ ...first, number: null }] }), null);
  assert.equal(repliesParams(null), null);
});

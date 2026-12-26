import { test } from 'node:test';
import assert from 'node:assert/strict';
import { addedPicture, withMark, withOutline } from '../js/pictures.js';
import { newReplies } from '../js/reply-lines.js';
import { messageComments, reviewMessage } from '../js/review-message.js';

const A = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
const B = 'b2c3d4e5f60718293a4b5c6d7e8f901234567890';
const OPENING = 'The user wrote these review comments in Heres, their Git client. Make the change each one asks for, then say by number what you did.';
const PLAIN = 'The user asks for replies in plain words, without code, file names or git terms.';
const PUSH = 'Commit the changes and push your branch: the user sees them in Heres from there.';
const ID = '1F3A9C2E-5B7D-4E8F-9A1B-2C3D4E5F6071';
const replyRequest = (example, number) => 'When a commit makes the change a comment asks for, add a line for that comment at the end of its message, '
  + `before your usual trailers and without a blank line between them: \`Heres-Reply: ${example} <what you changed, in one plain sentence>\`, `
  + `where ${number} is the comment's number.`;

const comment = (fields) => ({ key: 1, number: 1, commit: A, file: 'app.js', text: 'Fix it.', reply: null, ...fields });
const picture = (name) => addedPicture({ path: `/s/${name}.png`, width: 554, height: 1200 });
const marked = (name) => withOutline(withMark(picture(name), { x: 10, y: 20, width: 100, height: 40 }), `/s/${name}-marked.png`);
const review = (...comments) => ({ id: 'r1', comments, nextKey: comments.length + 1 });
const message = (comments, options = {}) => reviewMessage(comments, { review: ID, instructions: null, subjects: new Map(), ...options });
// the message's comment blocks and its closing, without the opening and the request for reply lines
const blocks = (comments, options) => message(comments, options).text.split('\n\n').slice(2);

test('messageComments numbers the drafts after the sent comments and takes them', () => {
  const sent = comment({ key: 1, number: 2 });
  const first = comment({ key: 2, number: null });
  const second = comment({ key: 3, number: null });

  const copy = messageComments(review(sent, second, first), null);

  assert.deepEqual(copy.comments.map(({ key, number }) => [key, number]), [[2, 3], [3, 4]]);
  assert.deepEqual(copy.review.comments.map(({ key, number }) => [key, number]), [[1, 2], [3, 4], [2, 3]]);
  assert.equal(copy.numbered, true);
});

test('messageComments without drafts takes the sent comments without a reply, by number, leaving the review as it is', () => {
  const replied = comment({ key: 1, number: 1, reply: { text: 'Done.', addressed: true } });
  const third = comment({ key: 2, number: 3 });
  const second = comment({ key: 3, number: 2 });
  const current = review(replied, third, second);

  const copy = messageComments(current, { key: null, text: '  ' });

  assert.deepEqual(copy, { review: current, comments: [second, third], numbered: false });
});

test('messageComments refuses while the editor holds text, as Send Review does', () => {
  const copy = messageComments(review(comment({ number: null })), { key: null, text: 'Half a thought' });

  assert.deepEqual(copy, { refusal: "Finish the comment you're writing first." });
});

test('messageComments refuses while the editor holds only a picture', () => {
  const place = comment({ key: null, number: null, text: '' });

  const copy = messageComments(review(comment({ number: null })), { key: null, place, text: '', picture: picture('a'), written: [], busy: null });

  assert.deepEqual(copy, { refusal: "Finish the comment you're writing first." });
});

for (const [name, current] of [
  ['no review', null],
  ['only replied comments', review(comment({ reply: { text: 'Done.', addressed: false } }))],
]) {
  test(`messageComments refuses ${name}`, () => {
    assert.deepEqual(messageComments(current, null), { refusal: 'Write a comment to copy it as a message.' });
  });
}

for (const [name, fields, heading] of [
  [
    'lines on a commit with a known subject', { lines: { side: 'new', start: 40, end: 42 } },
    '**1.** `app.js`, lines 40–42, in commit `a1b2c3d` (“New pricing page”)',
  ],
  ['a line on a commit without a known subject', { commit: B, lines: { side: 'new', start: 12, end: 12 } }, '**1.** `app.js`, line 12, in commit `b2c3d4e`'],
  ['a whole file', {}, '**1.** `app.js`, in commit `a1b2c3d` (“New pricing page”)'],
  ['the uncommitted changes', { commit: undefined, uncommitted: true }, '**1.** `app.js`, in the uncommitted changes'],
  ['a range', { base: B }, '**1.** `app.js`, in commits `b2c3d4e..a1b2c3d`'],
  ['the working tree against a base', { commit: undefined, base: B, uncommitted: true }, '**1.** `app.js`, in the working tree against `b2c3d4e`'],
  [
    'old-side lines', { lines: { side: 'old', start: 3, end: 5 } },
    '**1.** `app.js`, lines 3–5 of the old version, in commit `a1b2c3d` (“New pricing page”)',
  ],
]) {
  test(`reviewMessage heads a comment on ${name} with its file, lines and place`, () => {
    const [block] = blocks([comment(fields)], { subjects: new Map([[A, 'New pricing page']]) });

    assert.equal(block.split('\n')[0], heading);
  });
}

test('reviewMessage heads a comment on a commit with an empty message without its subject', () => {
  const [block] = blocks([comment()], { subjects: new Map([[A, '']]) });

  assert.equal(block.split('\n')[0], '**1.** `app.js`, in commit `a1b2c3d`');
});

for (const [side, label] of [['old', 'Removed text'], ['new', 'Text']]) {
  test(`reviewMessage names a prose quote on the ${side} side as ${label}`, () => {
    const [block] = blocks([comment({ quote: 'Cats from $12', side })]);

    assert.deepEqual(block.split('\n').slice(1), [`${label}: “Cats from $12”`, '> Fix it.']);
  });
}

test('reviewMessage gives a page comment its page, element, quote and screenshot, then its text', () => {
  const pin = comment({
    page: '/pricing', element: { path: 'main > h2', html: '<h2>Cats</h2>' }, quote: 'Cats', side: 'new', screenshot: '/s/1.png', text: 'Friendlier.',
  });

  const [block] = blocks([pin]);

  assert.deepEqual(block.split('\n').slice(1), ['Page: `/pricing`', 'Element: `main > h2`', 'Text: “Cats”', 'Screenshot 1', '> Friendlier.']);
});

test('reviewMessage gives a comment on a server\'s page its place, page, element and quote, without a file', () => {
  const element = { path: 'main > h1', html: '<h1>Get a quote</h1>' };
  const pin = comment({ file: undefined, page: '/quotes?pet=cat', element, quote: 'Get a quote', side: 'new' });

  assert.deepEqual(blocks([pin])[0].split('\n'), [
    '**1.** in commit `a1b2c3d`', 'Page: `/quotes?pet=cat`', 'Element: `main > h1`', 'Text: “Get a quote”', '> Fix it.',
  ]);
});

test('reviewMessage opens with the request, then the instructions after a space', () => {
  assert.equal(message([comment()], { instructions: PLAIN }).text.split('\n\n')[0], `${OPENING} ${PLAIN}`);
});

test('reviewMessage opens with the request alone without instructions', () => {
  assert.equal(message([comment()]).text, `${OPENING}\n\n${replyRequest('1f3a-1', 1)}\n\n**1.** \`app.js\`, in commit \`a1b2c3d\`\n> Fix it.`);
});

for (const [name, instructions] of [['with', PLAIN], ['without', null]]) {
  test(`reviewMessage ${name} instructions asks for reply lines in a paragraph of its own, before the comments`, () => {
    const parts = message([comment()], { instructions }).text.split('\n\n');

    assert.equal(parts[1], replyRequest('1f3a-1', 1));
  });
}

test('reviewMessage after a numbered copy asks for reply lines with the review\'s code and the first number it gave', () => {
  const sent = comment({ key: 1, number: 2, reply: { text: 'Done.', addressed: true } });
  const copy = messageComments({ ...review(sent, comment({ key: 2, number: null }), comment({ key: 3, number: null })), id: ID }, null);

  assert.equal(message(copy.comments, { review: copy.review.id }).text.split('\n\n')[1], replyRequest('1f3a-3', 3));
});

test('reviewMessage after a repeated copy asks for reply lines with the first number still without a reply', () => {
  const replied = comment({ key: 1, number: 1, reply: { text: 'Done.', addressed: true } });
  const copy = messageComments({ ...review(replied, comment({ key: 2, number: 3 }), comment({ key: 3, number: 2 })), id: ID }, null);

  assert.equal(message(copy.comments, { review: copy.review.id }).text.split('\n\n')[1], replyRequest('1f3a-2', 2));
});

test('newReplies reads the line reviewMessage asks for as a reply to its comment', () => {
  const [, asked] = message([comment({ number: 3 })]).text.split('\n\n');
  const line = asked.match(/`(.+)`/)[1].replace(/<.+>/, 'Made the heading friendlier');

  const { batches } = newReplies({ id: ID }, [{ hash: A, time: 1, message: `Friendlier heading\n\n${line}\nCo-Authored-By: Claude` }], []);

  assert.deepEqual(batches, [{ review: ID, replies: [{ comment: 3, text: 'Made the heading friendlier', addressed: true }] }]);
});

test('reviewMessage keeps a comment\'s diff lines in a diff block, each after its kind\'s character', () => {
  const diffLines = [
    { kind: ' ', old: 11, new: 11, text: 'a {' },
    { kind: '-', old: 12, new: null, text: '  color: #333;' },
    { kind: '+', old: null, new: 12, text: '  color: #999;' },
  ];

  const [block] = blocks([comment({ lines: { side: 'new', start: 12, end: 12 }, diffLines })]);

  assert.deepEqual(block.split('\n').slice(1), ['```diff', ' a {', '-  color: #333;', '+  color: #999;', '```', '> Fix it.']);
});

test('reviewMessage keeps 20 of 25 diff lines, followed by "…"', () => {
  const diffLines = Array.from({ length: 25 }, (_, index) => ({ kind: '+', old: null, new: index + 1, text: `line ${index + 1}` }));

  const lines = blocks([comment({ lines: { side: 'new', start: 1, end: 25 }, diffLines })])[0].split('\n');

  assert.deepEqual(lines.slice(1, 3), ['```diff', '+line 1']);
  assert.deepEqual(lines.slice(21, 25), ['+line 20', '…', '```', '> Fix it.']);
});

test('reviewMessage fences diff lines holding three backticks with four', () => {
  const diffLines = [{ kind: '+', old: null, new: 1, text: '```js' }];

  const [block] = blocks([comment({ lines: { side: 'new', start: 1, end: 1 }, diffLines })]);

  assert.deepEqual(block.split('\n').slice(1, 4), ['````diff', '+```js', '````']);
});

test('reviewMessage quotes a text of several lines line by line', () => {
  const [block] = blocks([comment({ text: 'First.\nSecond.' })]);

  assert.deepEqual(block.split('\n').slice(1), ['> First.', '> Second.']);
});

test('reviewMessage closes one screenshot with its attachment', () => {
  const { text, attachments } = message([comment({ screenshot: '/s/1.png' })]);

  assert.equal(text.split('\n\n').at(-1), 'Screenshot 1 follows as an attachment.');
  assert.deepEqual(attachments, ['/s/1.png']);
});

test('reviewMessage counts the screenshots in message order and closes several with their attachments', () => {
  const comments = [
    comment({ number: 1, screenshot: '/s/a.png' }),
    comment({ number: 2 }),
    comment({ number: 3, screenshot: '/s/b.png' }),
  ];

  const { text, attachments } = message(comments);

  const parts = text.split('\n\n');
  assert.deepEqual([parts[2].split('\n')[1], parts[4].split('\n')[1]], ['Screenshot 1', 'Screenshot 2']);
  assert.equal(parts.at(-1), 'Screenshots 1 to 2 follow as attachments, in that order.');
  assert.deepEqual(attachments, ['/s/a.png', '/s/b.png']);
});

for (const [name, added, line] of [
  ['without a mark', picture('a'), 'Picture 1, added by the user'],
  ['with a mark', marked('a'), 'Picture 1, added by the user, the area they mean outlined in red'],
]) {
  test(`reviewMessage names a picture ${name} before the comment's text`, () => {
    const [block] = blocks([comment({ picture: added })]);

    assert.deepEqual(block.split('\n').slice(1), [line, '> Fix it.']);
  });
}

test('reviewMessage names a comment\'s picture after its screenshot, counted with the screenshots', () => {
  const comments = [comment({ number: 1, screenshot: '/s/1.png' }), comment({ number: 2, screenshot: '/s/2.png', picture: marked('a') })];

  const { text, attachments } = message(comments);

  assert.deepEqual(text.split('\n\n')[3].split('\n').slice(1), [
    'Screenshot 2',
    'Picture 3, added by the user, the area they mean outlined in red',
    '> Fix it.',
  ]);
  assert.deepEqual(attachments, ['/s/1.png', '/s/2.png', '/s/a-marked.png']);
});

for (const [name, fields, noun, closing] of [
  ['one screenshot', [{ screenshot: '/s/1.png' }], 'screenshots', 'Screenshot 1 follows as an attachment.'],
  ['one picture', [{ picture: picture('a') }], 'pictures', 'Picture 1 follows as an attachment.'],
  [
    'two screenshots', [{ screenshot: '/s/1.png' }, { screenshot: '/s/2.png' }], 'screenshots',
    'Screenshots 1 to 2 follow as attachments, in that order.',
  ],
  ['two pictures', [{ picture: picture('a') }, { picture: marked('b') }], 'pictures', 'Pictures 1 to 2 follow as attachments, in that order.'],
  ['a screenshot and a picture', [{ screenshot: '/s/1.png', picture: picture('a') }], 'images', 'Images 1 to 2 follow as attachments, in that order.'],
]) {
  test(`reviewMessage with ${name} calls them ${noun} and closes with their attachments`, () => {
    const copied = message(fields.map((given, at) => comment({ number: at + 1, ...given })));

    assert.deepEqual([copied.noun, copied.text.split('\n\n').at(-1)], [noun, closing]);
  });
}

test('reviewMessage without attachments has no noun', () => {
  const { attachments, noun } = message([comment()]);

  assert.deepEqual([attachments, noun], [[], null]);
});

for (const [name, instructions, opening] of [['with', PLAIN, `${OPENING} ${PLAIN} ${PUSH}`], ['without', null, `${OPENING} ${PUSH}`]]) {
  test(`reviewMessage for a cloud session ${name} instructions ends its opening asking for a commit and a push`, () => {
    assert.equal(message([comment()], { instructions, cloud: true }).text.split('\n\n')[0], opening);
  });
}

test('reviewMessage for a cloud session names no screenshot or picture and has no attachments', () => {
  const pin = { page: '/pricing', element: { path: 'main > h2', html: '<h2>' }, quote: 'Cats', side: 'new' };
  const comments = [comment({ number: 1, ...pin, screenshot: '/s/1.png' }), comment({ number: 2, picture: marked('a') })];

  const { text, attachments, noun } = message(comments, { cloud: true });

  assert.deepEqual(text.split('\n\n').slice(2), [
    '**1.** `app.js`, in commit `a1b2c3d`\nPage: `/pricing`\nElement: `main > h2`\nText: “Cats”\n> Fix it.',
    '**2.** `app.js`, in commit `a1b2c3d`\n> Fix it.',
  ]);
  assert.deepEqual([attachments, noun], [[], null]);
});

test('reviewMessage to paste into a cloud session asks for a push and names its attachments', () => {
  const comments = [comment({ number: 1, screenshot: '/s/1.png' }), comment({ number: 2, picture: picture('a') })];

  const { text, attachments, noun } = message(comments, { cloud: true, attached: true });

  assert.equal(text.split('\n\n')[0], `${OPENING} ${PUSH}`);
  assert.deepEqual([attachments.length, noun], [2, 'images']);
  assert.match(text, /Images 1 to 2 follow as attachments, in that order\.$/);
});

test('reviewMessage builds the step\'s example: a page comment and a line comment', () => {
  const comments = [
    comment({
      number: 3, file: 'pricing.html', lines: { side: 'new', start: 40, end: 42 }, page: '/pricing',
      element: { path: 'main > section.prices > h2', html: '<h2>' }, quote: 'Cats from $12 a month', side: 'new', screenshot: '/s/x.png',
      text: 'Make it friendlier.',
    }),
    comment({
      number: 4, commit: undefined, uncommitted: true, file: 'styles.css', lines: { side: 'new', start: 12, end: 12 },
      diffLines: [{ kind: '-', old: 12, new: null, text: '  color: #333;' }, { kind: '+', old: null, new: 12, text: '  color: #999;' }],
      text: 'Too light to read.',
    }),
  ];

  const { text } = message(comments, { instructions: PLAIN, subjects: new Map([[A, 'New pricing page']]) });

  assert.equal(text, [
    `${OPENING} ${PLAIN}`,
    '',
    replyRequest('1f3a-3', 3),
    '',
    '**3.** `pricing.html`, lines 40–42, in commit `a1b2c3d` (“New pricing page”)',
    'Page: `/pricing`',
    'Element: `main > section.prices > h2`',
    'Text: “Cats from $12 a month”',
    'Screenshot 1',
    '> Make it friendlier.',
    '',
    '**4.** `styles.css`, line 12, in the uncommitted changes',
    '```diff',
    '-  color: #333;',
    '+  color: #999;',
    '```',
    '> Too light to read.',
    '',
    'Screenshot 1 follows as an attachment.',
  ].join('\n'));
});

for (const [name, fields, line] of [
  ['cells on a sheet', { file: 'budget.xlsx', sheet: 'Budget', range: 'B4:C6', side: 'new' }, 'Cells B4:C6 on sheet “Budget”'],
  ['a sheet', { file: 'budget.xlsx', sheet: 'Budget', side: 'new' }, 'Sheet “Budget”'],
  ['cells of a CSV file', { file: 'prices.csv', range: 'B4', side: 'new' }, 'Cells B4'],
  ['a setting', { file: 'plans.json', setting: ['plans', 1, 'price'], side: 'new' }, 'Setting `["plans",1,"price"]`'],
  ['a notebook cell with an id', { file: 'study.ipynb', cell: 3, cellId: 'a1b2', side: 'new' }, 'Notebook cell 3 (id `a1b2`)'],
  ['a notebook cell without an id', { file: 'study.ipynb', cell: 3, side: 'new' }, 'Notebook cell 3'],
  ['a Word paragraph', { file: 'wording.docx', paragraph: 12, side: 'new' }, 'Paragraph 12'],
  ['a PDF page', { file: 'brochure.pdf', pdfPage: 3, side: 'new' }, 'PDF page 3'],
  ['a slide', { file: 'pitch.pptx', slide: 4, side: 'new' }, 'Slide 4'],
]) {
  test(`reviewMessage names ${name} after the heading, with " of the old version" on old`, () => {
    const [onNew, onOld] = blocks([comment(fields), comment({ ...fields, side: 'old' })]);

    assert.deepEqual([onNew.split('\n')[1], onOld.split('\n')[1]], [line, `${line} of the old version`]);
  });
}

test('reviewMessage puts a Word comment\'s paragraph before its quote and screenshot', () => {
  const [block] = blocks([comment({ file: 'wording.docx', paragraph: 7, quote: 'or a broken tooth', side: 'new', screenshot: '/s/1.png' })]);

  assert.deepEqual(block.split('\n').slice(1), ['Paragraph 7', 'Text: “or a broken tooth”', 'Screenshot 1', '> Fix it.']);
});

test('reviewMessage gives a range\'s values in a block after its place, a tab between cells', () => {
  const [block] = blocks([comment({ file: 'budget.xlsx', sheet: 'Budget', range: 'B4:C5', values: [['Food', '£120'], ['Vet', '']], side: 'new' })]);

  assert.deepEqual(block.split('\n').slice(1), ['Cells B4:C5 on sheet “Budget”', '```', 'Food\t£120', 'Vet\t', '```', '> Fix it.']);
});

test('reviewMessage keeps 20 of 25 rows of values, followed by "…"', () => {
  const values = Array.from({ length: 25 }, (_, index) => [`${index + 1}`]);

  const lines = blocks([comment({ file: 'prices.csv', range: 'A1:A25', values, side: 'new' })])[0].split('\n');

  assert.deepEqual(lines.slice(2, 4), ['```', '1']);
  assert.deepEqual(lines.slice(22, 26), ['20', '…', '```', '> Fix it.']);
});

test('reviewMessage fences values holding a run of three backticks with four', () => {
  const [block] = blocks([comment({ file: 'notes.csv', range: 'A1:B1', values: [['```js', '`a`']], side: 'new' })]);

  assert.deepEqual(block.split('\n').slice(2, 5), ['````', '```js\t`a`', '````']);
});

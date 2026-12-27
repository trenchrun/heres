import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { parseLog } from '../js/parse.js';
import { addedPicture, withMark, withOutline } from '../js/pictures.js';
import {
  addDraft,
  addRefusal,
  applyReplies,
  cancelsOnEscape,
  checkText,
  commentFromSelection,
  commentLabel,
  countsText,
  cutText,
  deleteDraft,
  editRefusal,
  holdsText,
  holdsWork,
  lineFields,
  locateComment,
  numberDrafts,
  partLabel,
  placeComments,
  placeFields,
  quoteText,
  repliesNotice,
  reviewCounts,
  reviewParams,
  screenshotPaths,
  sendRefusal,
  stepOrder,
  unsentCount,
  updateDraft,
} from '../js/review.js';
import { loadFixtures, recorded, recordedDiff, recordedUncommitted } from './helpers.js';
import { textPatch } from '../js/text-patch.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;
const scripted = loadFixtures();
const edited = loadFixtures('scripted-edited');
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const commit = (subject) => commits.find((candidate) => candidate.subject === subject);
const edit = commit('Edit main');
const rangeBase = commit('Rename util').hash;
const rangeHead = commit('Empty commit').hash;
const onEdit = { kind: 'commit', hash: edit.hash, parent: edit.parents[0], firstParent: edit.parents[0] };
const uncommitted = { kind: 'uncommitted' };
const main = { path: 'src/app/main.txt', oldPath: null };

const patch = (diff) => parsePatch(diff)[0];
const editMain = patch(recordedDiff(scripted, 'Edit main', 'src/app/main.txt').diff);
const before = (path) => patch(recordedUncommitted(scripted, path).diff);
const after = (path) => patch(recordedUncommitted(edited, path).diff);
const at = (hunk, ...indices) => indices.map((index) => ({ hunk, index }));
const unified = (positions) => ({ positions, column: null });

const draftOn = (path, selection) => ({
  key: 1,
  number: null,
  ...commentFromSelection(uncommitted, { path, oldPath: null }, before(path), selection, git).fields,
  text: 'Fix this.',
  reply: null,
});

const handPatch = (...lines) => patch(['diff --git a/f.txt b/f.txt', '--- a/f.txt', '+++ b/f.txt', ...lines, ''].join('\n'));
const twoHunks = handPatch('@@ -1,2 +1,3 @@', ' a', '+x', ' b', '@@ -20,3 +21,3 @@', ' c', ' x', ' d');
const onNew = (start, ...texts) => ({
  key: 1,
  number: null,
  uncommitted: true,
  file: 'f.txt',
  lines: { side: 'new', start, end: start + texts.length - 1 },
  diffLines: texts.map((text, offset) => ({ kind: '+', old: null, new: start + offset, text })),
  text: 'Fix this.',
  reply: null,
});

const comment = (fields) => ({ key: 1, number: null, uncommitted: true, file: 'src/app/main.txt', text: 'Fix this.', reply: null, ...fields });
const sent = (number, key, fields = {}) => comment({ key, number, ...fields });
const draft = (key, fields = {}) => comment({ key, ...fields });
const review = (...comments) => ({ id: 'A1B2C3D4-0000-4000-8000-000000000001', comments, nextKey: 100 });
const reviewId = review().id;

const MARK = { x: 10, y: 20, width: 100, height: 40 };
const picture = (name) => addedPicture({ path: `/s/${name}.png`, width: 554, height: 1200 });
const marked = (name) => withOutline(withMark(picture(name), MARK), `/s/${name}-marked.png`);
const editorOn = (place, fields = {}) => ({ key: place.key, place, text: place.text, picture: place.picture ?? null, written: [], busy: null, ...fields });
const newEditor = (fields = {}) => editorOn(comment({ key: null, text: '' }), fields);

test('commentFromSelection puts a comment on "Edit main" on the commit, its file and the selected line', () => {
  assert.deepEqual(commentFromSelection(onEdit, main, editMain, unified(at(0, 3)), git), {
    fields: {
      commit: edit.hash,
      file: 'src/app/main.txt',
      lines: { side: 'new', start: 3, end: 3 },
      diffLines: [{ kind: '+', old: null, new: 3, text: 'let total = a + c' }],
    },
  });
});

test('commentFromSelection puts a comment in the Uncommitted mode on the uncommitted changes', () => {
  assert.deepEqual(commentFromSelection(uncommitted, main, before('src/app/main.txt'), unified(at(0, 3)), git), {
    fields: {
      uncommitted: true,
      file: 'src/app/main.txt',
      lines: { side: 'new', start: 3, end: 3 },
      diffLines: [{ kind: '+', old: null, new: 3, text: 'let sum = a + c' }],
    },
  });
});

test('commentFromSelection puts a comment in a commit range on its base and head', () => {
  const file = patch(recorded(scripted, 'fileDiff', { hash: rangeHead, parent: rangeBase, path: 'src/app/main.txt' }).diff);

  assert.deepEqual(commentFromSelection({ kind: 'range', base: rangeBase, head: rangeHead }, main, file, unified(at(0, 3)), git), {
    fields: {
      base: rangeBase,
      commit: rangeHead,
      file: 'src/app/main.txt',
      lines: { side: 'new', start: 21, end: 21 },
      diffLines: [{ kind: '+', old: null, new: 21, text: 'line 21' }],
    },
  });
});

test('commentFromSelection puts a comment in a range to the working tree on its base and the uncommitted changes', () => {
  const file = patch(recordedUncommitted(scripted, 'src/app/main.txt', rangeBase).diff);

  assert.deepEqual(commentFromSelection({ kind: 'range', base: rangeBase, head: null }, main, file, unified(at(1, 3)), git), {
    fields: {
      base: rangeBase,
      uncommitted: true,
      file: 'src/app/main.txt',
      lines: { side: 'new', start: 21, end: 21 },
      diffLines: [{ kind: '+', old: null, new: 21, text: 'line 21' }],
    },
  });
});

test('commentFromSelection puts removed and added lines selected in the unified layout on the new side, quoting both', () => {
  const { fields } = commentFromSelection(onEdit, main, editMain, unified(at(0, 2, 3)), git);

  assert.deepEqual([fields.lines, fields.diffLines], [
    { side: 'new', start: 3, end: 3 },
    [
      { kind: '-', old: 3, new: null, text: 'let total = a + b' },
      { kind: '+', old: null, new: 3, text: 'let total = a + c' },
    ],
  ]);
});

test('commentFromSelection puts only removed lines selected in the unified layout on the old side', () => {
  assert.deepEqual(commentFromSelection(onEdit, main, editMain, unified(at(0, 2)), git).fields.lines, { side: 'old', start: 3, end: 3 });
});

test('commentFromSelection puts a context row and a removed line selected in the split layout\'s old column on the old side', () => {
  const { fields } = commentFromSelection(onEdit, main, editMain, { positions: at(0, 1, 2), column: 'old' }, git);

  assert.deepEqual(fields.lines, { side: 'old', start: 2, end: 3 });
});

test('commentFromSelection without selected rows makes a comment on the file', () => {
  assert.deepEqual(commentFromSelection(onEdit, main, editMain, unified([]), git), { fields: { commit: edit.hash, file: 'src/app/main.txt' } });
});

test('commentFromSelection refuses without a shown place or file', () => {
  const refused = { refused: 'Select a file or lines in its diff to comment on them.' };

  assert.deepEqual(
    [commentFromSelection(null, main, editMain, unified([]), git), commentFromSelection(onEdit, null, null, unified([]), git)],
    [refused, refused],
  );
});

test('commentFromSelection refuses a commit shown against a parent other than its first', () => {
  assert.deepEqual(commentFromSelection({ ...onEdit, parent: rangeBase }, main, editMain, unified(at(0, 3)), git), {
    refused: 'Comments on a merge go on its diff with its first parent.',
  });
});

test('placeFields gives a comment\'s place without a file: a commit, the uncommitted changes or a range', () => {
  assert.deepEqual(
    [placeFields(onEdit, git), placeFields(uncommitted, git), placeFields({ kind: 'range', base: rangeBase, head: null }, git)],
    [{ fields: { commit: edit.hash } }, { fields: { uncommitted: true } }, { fields: { base: rangeBase, uncommitted: true } }],
  );
});

test('placeFields refuses nothing shown, and a commit shown against a parent other than its first', () => {
  assert.deepEqual(
    [placeFields(null, git), placeFields({ ...onEdit, parent: rangeBase }, git)],
    [{ refused: git.review.select }, { refused: git.review.merge }],
  );
});

test('commentFromSelection refuses in plain words', () => {
  assert.deepEqual(
    [
      commentFromSelection({ ...onEdit, parent: rangeBase }, main, editMain, unified(at(0, 3)), WORDS.plainWords),
      commentFromSelection(null, main, editMain, unified([]), WORDS.plainWords),
    ],
    [
      { refused: 'Comments on a version that combined a draft go on what changed since its first previous version.' },
      { refused: 'Select a file, or lines in what changed, to comment on them.' },
    ],
  );
});

test('commentFromSelection refuses lines in two hunks', () => {
  assert.deepEqual(commentFromSelection(onEdit, main, editMain, unified([...at(0, 6), ...at(1, 0)]), git), {
    refused: 'Select lines within one hunk to comment on them.',
  });
});

test('commentFromSelection takes 400 lines and refuses 401', () => {
  const big = patch(recordedDiff(scripted, 'Large file', 'big.txt').diff);
  const rows = (count) => unified(at(0, ...Array.from({ length: count }, (_, index) => index)));
  const selecting = (count) => commentFromSelection(onEdit, { path: 'big.txt', oldPath: null }, big, rows(count), git);

  assert.deepEqual([selecting(400).fields.lines, selecting(401)], [
    { side: 'new', start: 1, end: 400 },
    { refused: 'Select at most 400 lines to comment on them.' },
  ]);
});

test('locateComment moves the comments on src/helpers.txt\'s ALPHA and ZETA down the two lines the edit inserts above them', () => {
  const comments = [draftOn('src/helpers.txt', unified(at(0, 0, 1))), draftOn('src/helpers.txt', unified(at(0, 6, 7)))];

  assert.deepEqual(comments.map((entry) => [entry.lines, locateComment(after('src/helpers.txt'), entry)]), [
    [{ side: 'new', start: 1, end: 1 }, { state: 'moved', lines: { side: 'new', start: 3, end: 3 } }],
    [{ side: 'new', start: 6, end: 6 }, { state: 'moved', lines: { side: 'new', start: 8, end: 8 } }],
  ]);
});

test('locateComment marks the comment on main.txt\'s new line 3 outdated once the edit changes that line', () => {
  assert.deepEqual(locateComment(after('src/app/main.txt'), draftOn('src/app/main.txt', unified(at(0, 3)))), { state: 'outdated' });
});

test('locateComment keeps the comment on main.txt\'s old line 3 in place', () => {
  const onOld = draftOn('src/app/main.txt', { positions: at(0, 2), column: 'old' });

  assert.deepEqual(locateComment(after('src/app/main.txt'), onOld), { state: 'inPlace', lines: { side: 'old', start: 3, end: 3 } });
});

test('locateComment keeps the comment on notes/todo.md\'s first two lines in place after a line is appended', () => {
  const onTodo = draftOn('notes/todo.md', unified(at(0, 0, 1)));

  assert.deepEqual(locateComment(after('notes/todo.md'), onTodo), { state: 'inPlace', lines: { side: 'new', start: 1, end: 2 } });
});

test('locateComment moves a comment to the run of its text nearest its first line, whatever the lines\' kinds', () => {
  assert.deepEqual(locateComment(twoHunks, onNew(14, 'x')), { state: 'moved', lines: { side: 'new', start: 22, end: 22 } });
});

test('locateComment moves a comment between two equally near runs of its text to the earlier one', () => {
  assert.deepEqual(locateComment(twoHunks, onNew(12, 'x')), { state: 'moved', lines: { side: 'new', start: 2, end: 2 } });
});

test('locateComment marks a comment outdated when its text runs on only from one hunk into the next', () => {
  assert.deepEqual(locateComment(twoHunks, onNew(8, 'b', 'c')), { state: 'outdated' });
});

test('locateComment can\'t tell where lines are in a binary file\'s diff', () => {
  const lines = { lines: { side: 'new', start: 1, end: 1 }, diffLines: [{ kind: '+', old: null, new: 1, text: 'x' }] };
  const logo = { ...draftOn('assets/logo.png', unified([])), ...lines };

  assert.deepEqual(locateComment(before('assets/logo.png'), logo), { state: 'unknown' });
});

test('locateComment puts a comment without lines on the file', () => {
  assert.deepEqual(locateComment(editMain, comment({})), { state: 'file' });
});

test('placeComments puts a moved comment under the row of its new last line, on its side', () => {
  const zeta = draftOn('src/helpers.txt', unified(at(0, 6, 7)));
  const file = after('src/helpers.txt');
  const { top, under } = placeComments(file, [zeta], true);
  const rows = [...under].map(([key, entries]) => {
    const [hunk, index] = key.split(':').map(Number);
    const line = file.hunks[hunk].lines[index];
    return [`${line.kind}${line.text}`, entries.map((entry) => [entry.comment, entry.located.state, entry.side])];
  });

  assert.deepEqual({ top, rows }, { top: [], rows: [['+ZETA', [[zeta, 'moved', 'new']]]] });
});

test('placeComments puts outdated and file comments at the top, in order', () => {
  const outdated = draftOn('src/app/main.txt', unified(at(0, 3)));
  const onFile = draftOn('src/app/main.txt', unified([]));
  const { top, under } = placeComments(after('src/app/main.txt'), [outdated, onFile], true);

  assert.deepEqual({ top, under: under.size }, {
    top: [
      { comment: outdated, located: { state: 'outdated' } },
      { comment: onFile, located: { state: 'file' } },
    ],
    under: 0,
  });
});

test('locateComment puts a page comment at the top, with or without its element\'s lines', () => {
  const page = { page: '/plans.html', side: 'new' };
  const withLines = comment({ ...page, lines: { side: 'new', start: 12, end: 14 } });

  assert.deepEqual([locateComment(editMain, comment(page)), locateComment(editMain, withLines)], [{ state: 'page' }, { state: 'page' }]);
});

test('placeComments puts a page comment at the top, also when the diff shows no rows', () => {
  const onPage = comment({ page: '/plans.html', side: 'new', lines: { side: 'new', start: 1, end: 1 } });
  const shown = placeComments(after('src/app/main.txt'), [onPage], true);
  const noRows = placeComments(after('src/app/main.txt'), [onPage], false);

  assert.deepEqual([shown.top, shown.under.size, noRows.top], [[{ comment: onPage, located: { state: 'page' } }], 0, [{ comment: onPage, located: { state: 'page' } }]]);
});

test('placeComments puts every comment at the top, unknown, when the diff shows no rows', () => {
  const onOld = draftOn('src/app/main.txt', { positions: at(0, 2), column: 'old' });
  const { top, under } = placeComments(after('src/app/main.txt'), [onOld], false);

  assert.deepEqual({ top, under: under.size }, { top: [{ comment: onOld, located: { state: 'unknown' } }], under: 0 });
});

test('commentLabel names a moved comment under its lines by its current lines', () => {
  const moved = comment({ lines: { side: 'new', start: 40, end: 42 } });
  const located = { state: 'moved', lines: { side: 'new', start: 45, end: 47 } };

  assert.equal(commentLabel(moved, { placement: 'under', kind: 'uncommitted', located }, git), 'Lines 45–47');
});

test('commentLabel names an old line under it', () => {
  const lines = { side: 'old', start: 12, end: 12 };

  assert.equal(commentLabel(comment({ lines }), { placement: 'under', kind: 'uncommitted', located: { state: 'inPlace', lines } }, git), 'Old line 12');
});

test('commentLabel names a comment on the file at the top', () => {
  assert.equal(commentLabel(comment({}), { placement: 'top', kind: 'uncommitted', located: { state: 'file' } }, git), 'File');
});

test('commentLabel names an outdated comment at the top by the lines it was written on', () => {
  const outdated = comment({ lines: { side: 'new', start: 40, end: 42 } });

  assert.equal(commentLabel(outdated, { placement: 'top', kind: 'uncommitted', located: { state: 'outdated' } }, git), 'Lines 40–42');
});

test('commentLabel names a comment in the details pane by its file, what doesn\'t change it, and its lines', () => {
  const onUtil = comment({ file: 'src/util.txt', lines: { side: 'new', start: 3, end: 4 } });

  assert.equal(commentLabel(onUtil, { placement: 'details', kind: 'uncommitted' }, git), 'src/util.txt, which has no uncommitted changes · Lines 3–4');
});

test('commentLabel names a page comment by its page and its element\'s lines, in both vocabularies', () => {
  const lines = { side: 'new', start: 12, end: 14 };
  const onPage = comment({ page: '/plans.html', side: 'new', lines });
  const place = { placement: 'top', kind: 'uncommitted', located: { state: 'page' } };

  assert.deepEqual([commentLabel(onPage, place, git), commentLabel(onPage, place, plain)], ['Page /plans.html · lines 12–14', 'Page /plans.html · lines 12–14']);
});

test('commentLabel names a page comment without lines, or on the Before page\'s old line, by its page', () => {
  const place = { placement: 'top', kind: 'uncommitted', located: { state: 'page' } };
  const before = comment({ page: '/?q=1', side: 'old', lines: { side: 'old', start: 3, end: 3 } });

  assert.deepEqual([commentLabel(comment({ page: '/', side: 'new' }), place, git), commentLabel(before, place, git)], ['Page /', 'Page /?q=1 · old line 3']);
});

test('commentLabel names a marked page comment in the margin by its file and lines, and one on the page by its page', () => {
  const place = { placement: 'margin', kind: 'commit', located: { state: 'found' } };
  const pinned = comment({ file: 'index.html', page: '/', side: 'new', quote: 'Care', lines: { side: 'new', start: 4, end: 6 } });
  const unplaced = comment({ file: 'index.html', page: '/', side: 'old', element: { path: 'body > p', html: '<p>' } });

  assert.deepEqual(
    [commentLabel(pinned, place, git), commentLabel(unplaced, place, plain), commentLabel(comment({ page: '/?q=1', side: 'new' }), place, git)],
    ['index.html · Lines 4–6', 'index.html', 'Page /?q=1'],
  );
});

test('commentLabel names a page comment in the details pane by its file, what doesn\'t change it, and its page', () => {
  const onPage = comment({ file: 'site/plans.html', page: '/plans.html', side: 'new', lines: { side: 'new', start: 2, end: 2 } });

  assert.equal(
    commentLabel(onPage, { placement: 'details', kind: 'commit' }, plain),
    "site/plans.html, which this version doesn't change · Page /plans.html · line 2",
  );
});

test('commentLabel names a comment on a server\'s page by its page, after what the details pane shows it on', () => {
  const pinned = comment({ file: undefined, page: '/quotes', side: 'new', quote: 'Get a quote', element: { path: 'h1', html: '<h1>' } });

  assert.equal(commentLabel(pinned, { placement: 'margin', kind: 'uncommitted', located: { state: 'found' } }, plain), 'Page /quotes');
  assert.equal(commentLabel(pinned, { placement: 'details', kind: 'commit' }, git), 'On this commit · Page /quotes');
});

const PARTS = [
  ['cells on a sheet', { file: 'budget.xlsx', sheet: 'Budget', range: 'B4:C6', side: 'new' }, 'Budget · B4:C6', 'Budget · B4:C6'],
  ['a sheet', { file: 'budget.xlsx', sheet: 'Budget', side: 'new' }, 'Budget', 'Budget'],
  ['cells of a CSV file', { file: 'prices.csv', range: 'B4', side: 'new' }, 'B4', 'B4'],
  ['a setting', { file: 'plans.json', setting: ['plans', 1, 'price'], side: 'new' }, 'plans › [1] › price', 'plans › item 2 › price'],
  ['a notebook cell', { file: 'study.ipynb', cell: 3, cellId: 'a1b2', side: 'new' }, 'Cell 3', 'Cell 3'],
  ['a Word paragraph', { file: 'wording.docx', paragraph: 12, side: 'old' }, 'Paragraph 12', 'Paragraph 12'],
  ['a PDF page', { file: 'brochure.pdf', pdfPage: 3, side: 'new' }, 'Page 3', 'Page 3'],
  ['a slide', { file: 'pitch.pptx', slide: 4, side: 'new' }, 'Slide 4', 'Slide 4'],
];

for (const [name, fields, gitLabel, plainLabel] of PARTS) {
  test(`partLabel names ${name} in both vocabularies, and commentLabel names it so under and at the top`, () => {
    const onPart = comment(fields);
    const labels = ['under', 'top'].map((placement) => commentLabel(onPart, { placement, kind: 'commit', located: { state: 'found' } }, git));

    assert.deepEqual([partLabel(onPart, git), partLabel(onPart, plain), ...labels], [gitLabel, plainLabel, gitLabel, gitLabel]);
  });
}

test('partLabel is null for a comment without a part', () => {
  const quoted = comment({ quote: 'Cats', side: 'new', lines: { side: 'new', start: 1, end: 1 } });

  assert.deepEqual([partLabel(comment({}), git), partLabel(quoted, git)], [null, null]);
});

test('commentLabel names a comment with a part in the details pane by its file, what doesn\'t change it, and its part', () => {
  const onCells = comment({ file: 'budget.xlsx', sheet: 'Budget', range: 'B4:C6', side: 'new' });

  assert.deepEqual(
    [commentLabel(onCells, { placement: 'details', kind: 'commit' }, git), commentLabel(onCells, { placement: 'details', kind: 'uncommitted' }, plain)],
    ["budget.xlsx, which this commit doesn't change · Budget · B4:C6", 'budget.xlsx, which has no unsaved changes · Budget · B4:C6'],
  );
});

test('commentLabel names a Word comment beside its quote by its file, and one beside its paragraph without a quote by its paragraph', () => {
  const place = { placement: 'beside', kind: 'commit', located: { state: 'found' } };
  const quoted = comment({ file: 'policy/wording.docx', quote: 'or a broken tooth', side: 'new', paragraph: 7 });

  assert.deepEqual([commentLabel(quoted, place, git), commentLabel(comment({ file: 'policy/wording.docx', paragraph: 7, side: 'new' }), place, plain)], [
    'policy/wording.docx',
    'Paragraph 7',
  ]);
});

test('addDraft starts a review with an id from newId, then adds drafts to it without numbers and with distinct keys', () => {
  const fields = { uncommitted: true, file: 'src/app/main.txt' };
  const ids = ['FIRST', 'SECOND'];
  const result = addDraft(addDraft(null, fields, 'One.', () => ids.shift()), fields, 'Two.', () => ids.shift());

  const keys = new Set(result.comments.map((entry) => entry.key)).size;

  assert.deepEqual({ id: result.id, comments: result.comments.map(({ number, text, file }) => ({ number, text, file })), keys }, {
    id: 'FIRST',
    comments: [
      { number: null, text: 'One.', file: 'src/app/main.txt' },
      { number: null, text: 'Two.', file: 'src/app/main.txt' },
    ],
    keys: 2,
  });
});

test('updateDraft replaces a draft\'s text', () => {
  assert.deepEqual(updateDraft(review(sent(1, 1), draft(2)), 2, 'Edited.').comments.map((entry) => entry.text), ['Fix this.', 'Edited.']);
});

for (const [name, held, given, kept] of [
  ['keeps a draft\'s picture without one given', marked('a'), undefined, marked('a')],
  ['adds a picture to a draft without one', undefined, picture('a'), picture('a')],
  ['replaces a draft\'s picture', marked('a'), picture('b'), picture('b')],
]) {
  test(`updateDraft ${name}`, () => {
    const updated = updateDraft(review(draft(1, { picture: held })), 1, 'Edited.', given);

    assert.deepEqual(updated.comments, [draft(1, { text: 'Edited.', picture: kept })]);
  });
}

test('updateDraft removes a draft\'s picture for null, leaving the other drafts\'', () => {
  const updated = updateDraft(review(draft(1, { picture: marked('a') }), draft(2, { picture: picture('b') })), 1, 'Edited.', null);

  assert.deepEqual(updated.comments, [draft(1, { text: 'Edited.' }), draft(2, { picture: picture('b') })]);
});

test('updateDraft and deleteDraft throw for a sent comment', () => {
  const withSent = review(sent(1, 1), draft(2));

  assert.throws(() => updateDraft(withSent, 1, 'Edited.'), /^Error: No draft with key 1: /);
  assert.throws(() => deleteDraft(withSent, 1), /^Error: No draft with key 1: /);
});

test('deleteDraft removes a draft, and leaves no review once the last comment goes', () => {
  const remaining = deleteDraft(review(draft(1), draft(2)), 1);

  assert.deepEqual([remaining.comments.map((entry) => entry.key), deleteDraft(remaining, 2)], [[2], null]);
});

test('reviewCounts counts drafts, every sent comment, and the addressed and answered ones among them', () => {
  const addressed = sent(1, 1, { reply: { text: 'Done.', addressed: true } });
  const answered = sent(2, 2, { reply: { text: 'No.', addressed: false } });

  assert.deepEqual(reviewCounts(review(addressed, answered, sent(3, 3), draft(4))), { drafts: 1, sent: 3, addressed: 1, answered: 1 });
});

test('countsText lists the non-zero counts, with draft singular or plural', () => {
  assert.deepEqual(
    [countsText({ drafts: 1, sent: 3, addressed: 1, answered: 1 }), countsText({ drafts: 2, sent: 0, addressed: 0, answered: 0 })],
    ['1 draft · 3 sent · 1 addressed · 1 answered', '2 drafts'],
  );
});

test('stepOrder goes through sent comments by number, then drafts in the order written', () => {
  assert.deepEqual(stepOrder(review(draft(5), sent(2, 1), draft(3), sent(1, 4))), [4, 1, 3, 5]);
});

test('numberDrafts numbers the drafts after the highest sent number, in the order written', () => {
  const result = numberDrafts(review(sent(1, 2), sent(2, 1), draft(5), draft(3)));

  assert.deepEqual({ numbers: result.review.comments.map((entry) => [entry.key, entry.number]), sent: result.sent }, {
    numbers: [
      [2, 1],
      [1, 2],
      [5, 4],
      [3, 3],
    ],
    sent: [3, 4],
  });
});

test('numberDrafts with keys numbers only those drafts, in the order written, and leaves the others drafts', () => {
  const result = numberDrafts(review(sent(1, 1), draft(5), draft(3), draft(4)), [5, 3]);

  assert.deepEqual({ numbers: result.review.comments.map((entry) => [entry.key, entry.number]), sent: result.sent }, {
    numbers: [
      [1, 1],
      [5, 3],
      [3, 2],
      [4, null],
    ],
    sent: [2, 3],
  });
});

test('applyReplies sets the named comment\'s reply, replacing an earlier one', () => {
  const answered = sent(1, 1, { reply: { text: 'Later.', addressed: false } });
  const result = applyReplies(review(answered, sent(2, 2)), { review: reviewId, replies: [{ comment: 1, text: 'Renamed it.', addressed: true }] });

  assert.deepEqual({ ...result, review: result.review.comments.map((entry) => entry.reply) }, {
    review: [{ text: 'Renamed it.', addressed: true }, null],
    applied: [1],
    unknown: [],
    closed: false,
  });
});

test('applyReplies lists the numbers the review hasn\'t sent as unknown', () => {
  const batch = { review: reviewId, replies: [{ comment: 9, text: 'Done.', addressed: true }, { comment: 2, text: 'Done.', addressed: true }] };
  const { applied, unknown } = applyReplies(review(sent(1, 1), sent(2, 2), draft(3)), batch);

  assert.deepEqual({ applied, unknown }, { applied: [2], unknown: [9] });
});

test('applyReplies to a review the window no longer has reports it closed and changes nothing', () => {
  const current = review(sent(1, 1));
  const batch = { review: 'A1B2C3D4-0000-4000-8000-000000000002', replies: [{ comment: 1, text: 'Done.', addressed: true }] };

  assert.deepEqual([applyReplies(null, batch), applyReplies(current, batch)], [
    { review: null, applied: [], unknown: [], closed: true },
    { review: current, applied: [], unknown: [], closed: true },
  ]);
});

test('reviewParams gives the sent comments in number order, leaving out drafts, keys and absent fields', () => {
  const lines = { side: 'old', start: 3, end: 3 };
  const diffLines = [{ kind: '-', old: 3, new: null, text: 'let total = a + c' }];
  const reply = { text: 'Kept it.', addressed: false };
  const onCommit = comment({ key: 1, number: 1, uncommitted: undefined, commit: edit.hash });
  const params = reviewParams(review(sent(2, 3, { lines, diffLines, reply }), draft(2), onCommit));

  assert.deepEqual(params, {
    id: reviewId,
    comments: [
      { number: 1, commit: edit.hash, file: 'src/app/main.txt', text: 'Fix this.' },
      { number: 2, uncommitted: true, file: 'src/app/main.txt', lines, diffLines, text: 'Fix this.', reply },
    ],
  });
});

test('reviewParams leaves out the HEAD an uncommitted comment was written on', () => {
  const params = reviewParams(review(sent(1, 1, { head: edit.hash })));

  assert.deepEqual(params.comments, [{ number: 1, uncommitted: true, file: 'src/app/main.txt', text: 'Fix this.' }]);
});

test('reviewParams gives a picture\'s path, and its mark when it has one, without the page\'s own fields', () => {
  const params = reviewParams(review(sent(1, 1, { picture: picture('a') }), sent(2, 2, { picture: marked('b') })));

  assert.deepEqual(params.comments.map((entry) => entry.picture), [{ path: '/s/a.png' }, { path: '/s/b-marked.png', rect: MARK }]);
});

test('reviewParams names the cloud session a comment was sent to', () => {
  const params = reviewParams(review(sent(1, 1, { session: 'session_01AbCdEfGh' }), sent(2, 2)));

  assert.deepEqual(params.comments.map((entry) => entry.session), ['session_01AbCdEfGh', undefined]);
});

test('reviewParams is null while nothing is sent', () => {
  assert.deepEqual([reviewParams(null), reviewParams(review(draft(1)))], [null, null]);
});

test('unsentCount counts the drafts', () => {
  assert.equal(unsentCount(review(sent(1, 1), draft(2), draft(3)), null), 2);
});

test('unsentCount adds a new comment while its editor holds text, not while it is blank or edits a draft', () => {
  const current = review(sent(1, 1), draft(2));
  const editors = [{ key: null, text: 'Rename it.' }, { key: null, text: ' \n' }, { key: 2, text: 'Edited.' }];

  assert.deepEqual(editors.map((editor) => unsentCount(current, editor)), [2, 1, 1]);
});

test('unsentCount adds a new comment while its editor holds only a picture', () => {
  assert.equal(unsentCount(review(draft(2)), newEditor({ picture: picture('a') })), 2);
});

test('checkText refuses blank text', () => {
  assert.deepEqual(['', ' \n\t'].map(checkText), ['Write a comment first.', 'Write a comment first.']);
});

test('checkText takes 2,000 UTF-16 code units and refuses 2,001, counting an emoji as two', () => {
  const shorten = 'Shorten the comment to 2,000 characters.';

  assert.deepEqual([checkText('a'.repeat(2000)), checkText('a'.repeat(2001)), checkText(`${'a'.repeat(1999)}😀`)], [null, shorten, shorten]);
});

test('addRefusal refuses a 101st comment', () => {
  const holding = (count) => review(...Array.from({ length: count }, (_, i) => sent(i + 1, i + 1)));

  assert.deepEqual([addRefusal(holding(99), null), addRefusal(holding(100), null)], [
    null,
    'A review holds at most 100 comments. Close this one to start another.',
  ]);
});

test('addRefusal refuses while the editor holds text, not while it is blank', () => {
  assert.deepEqual([addRefusal(null, { key: null, text: 'Rename it.' }), addRefusal(null, { key: null, text: '' })], [
    "Finish the comment you're writing first.",
    null,
  ]);
});

test('holdsText is true for an editor with text that isn\'t blank', () => {
  assert.deepEqual([null, { key: null, text: ' \n' }, { key: 2, text: 'Edited.' }].map(holdsText), [false, false, true]);
});

const withPicture = draft(2, { picture: marked('a') });
for (const [name, editor, holds] of [
  ['a new comment without a picture', newEditor(), false],
  ['a new comment with an added picture', newEditor({ picture: picture('a') }), true],
  ['a draft\'s blanked text and its picture unchanged', editorOn(withPicture, { text: ' ' }), false],
  ['a draft\'s blanked text and an added picture', editorOn(draft(2), { text: '', picture: picture('a') }), true],
  [
    'a draft\'s blanked text and its picture marked again',
    editorOn(withPicture, { text: '', picture: withMark(marked('a'), { ...MARK, x: 11 }) }), true,
  ],
  ['a draft\'s blanked text and its picture removed', editorOn(withPicture, { text: '', picture: null }), true],
]) {
  test(`holdsWork is ${holds} for ${name}, and Esc ${holds ? 'keeps' : 'cancels'} its editor`, () => {
    assert.deepEqual([holdsWork(editor), cancelsOnEscape(editor)], [holds, !holds]);
  });
}

test('holdsWork is true for text that isn\'t blank, and false without an editor', () => {
  assert.deepEqual([holdsWork(newEditor({ text: 'Rename it.' })), holdsWork(null)], [true, false]);
});

test('cancelsOnEscape is true for a draft\'s unchanged text, unless its picture changed, and false for changed text', () => {
  const editors = [editorOn(withPicture), editorOn(withPicture, { picture: null }), editorOn(withPicture, { text: 'Edited.' })];

  assert.deepEqual(editors.map(cancelsOnEscape), [true, false, false]);
});

test('addRefusal, sendRefusal and editRefusal of another draft refuse while the editor holds only a picture', () => {
  const holding = newEditor({ picture: picture('a') });
  const current = review(draft(2));

  const refusals = [addRefusal(current, holding), sendRefusal(current, holding), editRefusal(holding, 2)];

  assert.deepEqual(refusals, Array(3).fill("Finish the comment you're writing first."));
});

test('sendRefusal refuses while the editor holds text, then without drafts', () => {
  const holding = { key: null, text: 'Rename it.' };

  assert.deepEqual(
    [sendRefusal(review(draft(1)), holding), sendRefusal(review(sent(1, 1)), null), sendRefusal(null, null), sendRefusal(review(draft(1)), { key: 1, text: '' })],
    ["Finish the comment you're writing first.", 'Write a comment to send a review.', 'Write a comment to send a review.', null],
  );
});

test('repliesNotice names the comment replied to, or lists several in number order', () => {
  const outcome = (applied) => ({ applied, unknown: [], closed: false });

  assert.deepEqual([repliesNotice([outcome([3])]), repliesNotice([outcome([6, 3]), outcome([4])]), repliesNotice([outcome([2, 1])])], [
    'Your agent replied to comment 3.',
    'Your agent replied to comments 3, 4 and 6.',
    'Your agent replied to comments 1 and 2.',
  ]);
});

test('repliesNotice names a closed review and the numbers the review hasn\'t sent', () => {
  const outcomes = [
    { applied: [1], unknown: [9], closed: false },
    { applied: [], unknown: [], closed: true },
  ];

  assert.deepEqual([repliesNotice(outcomes), repliesNotice([{ applied: [], unknown: [9, 10], closed: false }])], [
    "Your agent replied to comment 1. Your agent replied to a review you closed. Your agent replied to comment 9, which isn't in your review.",
    "Your agent replied to comments 9 and 10, which aren't in your review.",
  ]);
});

test('repliesNotice is empty without replies', () => {
  assert.equal(repliesNotice([]), '');
});

test('editRefusal refuses editing a draft while the editor holds text for another comment', () => {
  const holding = { key: null, text: 'Rename it.' };

  assert.deepEqual([editRefusal(holding, 2), editRefusal({ key: 2, text: 'Edited.' }, 2), editRefusal({ key: null, text: '' }, 2), editRefusal(null, 2)], [
    "Finish the comment you're writing first.",
    null,
    null,
    null,
  ]);
});

test('addDraft takes a comment\'s fields from a comment-shaped place, giving it its own key, no number and the text', () => {
  const place = { key: null, number: null, uncommitted: true, file: 'f.txt', text: '', reply: null };
  const added = addDraft(review(sent(1, 1)), place, 'Fix this.', () => 'unused').comments.at(-1);

  assert.deepEqual(added, { key: 100, number: null, uncommitted: true, file: 'f.txt', text: 'Fix this.', reply: null });
});

test('quoteText makes whitespace runs one space and trims; blank text gives an empty quote', () => {
  assert.deepEqual([quoteText('  The town\n\twas   small. '), quoteText(' \n\t')], ['The town was small.', '']);
});

test('quoteText keeps 1,000 code units and cuts 1,001 at the last space before the limit, followed by "…"', () => {
  const words = `${'word '.repeat(199)}abcde`;
  const longer = `${words}f`;

  assert.deepEqual([quoteText(words), quoteText(longer)], [words, `${'word '.repeat(199).trimEnd()}…`]);
  assert.equal(quoteText(longer).length, 995);
});

test('quoteText cuts at a space just before the limit, dropping the space', () => {
  const text = `${'a'.repeat(999)} bc`;

  assert.equal(quoteText(text), `${'a'.repeat(999)}…`);
});

test('quoteText cuts a quote without a space before the limit at 999 code units', () => {
  const quote = quoteText(`${'a'.repeat(1200)} end`);

  assert.deepEqual([quote.length, quote.at(-1), quote.at(-2)], [1000, '…', 'a']);
});

test('cutText keeps a text within the limit and cuts a longer one to the limit, "…" last', () => {
  assert.deepEqual([cutText('abcde', 5), cutText('abcdef', 5), cutText('', 5)], ['abcde', 'abcd…', '']);
});

test('cutText never splits an emoji\'s two code units', () => {
  assert.equal(cutText('abc😀def', 5), 'abc…');
});

test('screenshotPaths lists the comments\' screenshots in order, leaving out comments without one', () => {
  const comments = [
    { key: 1, screenshot: '/s/a.png' },
    { key: 2 },
    { key: 3, screenshot: null },
    { key: 4, screenshot: '/s/b.png' },
  ];

  assert.deepEqual(screenshotPaths(comments), ['/s/a.png', '/s/b.png']);
});

test('screenshotPaths lists a comment\'s screenshot, its picture and the outlined copy, each once', () => {
  const comments = [draft(1, { screenshot: '/s/shot.png', picture: marked('a') }), draft(2, { picture: picture('b') })];

  assert.deepEqual(screenshotPaths(comments), ['/s/shot.png', '/s/a.png', '/s/a-marked.png', '/s/b.png']);
});

test('screenshotPaths of no comments is empty', () => {
  assert.deepEqual(screenshotPaths([]), []);
});

test('lineFields gives the lines of hunk rows on a side, quoting every row, the other side\'s too', () => {
  const file = textPatch('a\nb\nc\n', 'a\nB\nc\nd\n');
  const quoted = [
    { kind: '-', old: 2, new: null, text: 'b' },
    { kind: '+', old: null, new: 2, text: 'B' },
    { kind: ' ', old: 3, new: 3, text: 'c' },
  ];

  assert.deepEqual(lineFields(file, [3, 1, 2], 'new'), { lines: { side: 'new', start: 2, end: 3 }, diffLines: quoted });
  assert.deepEqual(lineFields(file, [1, 2, 3], 'old'), { lines: { side: 'old', start: 2, end: 3 }, diffLines: quoted });
});

test('lineFields is null for no rows, rows without a line on the side, and more than 400 lines', () => {
  const lines = (count) => Array.from({ length: count }, (_, index) => `${index}\n`).join('');
  const file = textPatch('', lines(401));

  assert.equal(lineFields(file, [], 'new'), null);
  assert.equal(lineFields(file, [0], 'old'), null);
  assert.equal(lineFields(file, Array.from({ length: 400 }, (_, index) => index), 'new').diffLines.length, 400);
  assert.equal(lineFields(file, Array.from({ length: 401 }, (_, index) => index), 'new'), null);
});

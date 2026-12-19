import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { readDocx, wordDiff } from '../js/docx.js';
import { leafDiff, proseDiff } from '../js/prose-diff.js';
import { changeDraft, changesOf, itemShowingRow, itemText, locateQuote, placeProseComments, selectionFields, sideText, stackCards } from '../js/prose-comments.js';
import { placeNotes } from '../js/notes.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded, recordedContent, recordedDiff } from './helpers.js';

function patch(...lines) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const header = `@@ -${oldCount === 0 ? 0 : 1},${oldCount} +${newCount === 0 ? 0 : 1},${newCount} @@`;
  return parsePatch(['diff --git a/f.md b/f.md', '--- a/f.md', '+++ b/f.md', header, ...lines, ''].join('\n'))[0];
}

const git = WORDS.gitTerms;
const proseOf = (file) => proseDiff(file, 'markdown').items;
const run = (item, text, deleted = false) => ({ item, deleted, text });
const context = (old, number, text) => ({ kind: ' ', old, new: number, text });
const removed = (old, text) => ({ kind: '-', old, new: null, text });
const added = (number, text) => ({ kind: '+', old: null, new: number, text });

const town = patch(' # Title', ' ', '-The town was small and', '+The town was tiny and', ' quiet.', ' ', ' The end.');
const townItems = proseOf(town);
const texts = (items, side) => items.map((item) => itemText(item, side));

test('a paragraph\'s text has its hard break as a space and leaves its images out', () => {
  const items = proseOf(patch(' The quay was  ', ' wet ![map](map.png) and   cold.'));

  assert.deepEqual(texts(items, 'new'), ['The quay was wet and cold.']);
});

test('a heading, a code block, a table\'s rows and a rule have their texts, the rule none', () => {
  const items = proseOf(patch(' # The *harbour*', ' ', ' ```js', ' let  a = 1;', ' ```', ' ', ' | Boat | Time |', ' |---|---|', ' | Night Mail | 22:05 |', ' ', ' ---'));

  assert.deepEqual(texts(items, 'old'), ['The harbour', 'let a = 1;', 'Boat Time', 'Night Mail 22:05', '']);
});

test('a changed paragraph has its equal and inserted words on new, its equal and deleted words on old', () => {
  const items = proseOf(patch(' # Title', ' ', '-The town was small and', '+The town was tiny and', ' quiet.'));

  assert.deepEqual([itemText(items[1], 'new'), itemText(items[1], 'old')], ['The town was tiny and quiet.', 'The town was small and quiet.']);
});

test('a changed table row has each cell\'s words of its side', () => {
  const items = proseOf(patch(' | Boat | Time |', ' |---|---|', '-| Night Mail | 22:05 |', '+| Night Mail | 22:35 |'));

  assert.deepEqual([itemText(items[1], 'new'), itemText(items[1], 'old')], ['Night Mail 22:35', 'Night Mail 22:05']);
});

test('a removed block is on old only, an added one on new only', () => {
  const items = proseOf(patch(' First.', ' ', '-A dog ran the quay.', '-', ' Last.', '+', '+At the top, the house.'));

  assert.deepEqual([texts(items, 'old'), texts(items, 'new')], [
    ['First.', 'A dog ran the quay.', 'Last.', null],
    ['First.', null, 'Last.', 'At the top, the house.'],
  ]);
});

test('a side\'s text joins its items\' texts by one space, each item spanning its own text, and leaves out items without text', () => {
  const items = proseOf(patch(' First.', ' ', '-A dog ran the quay.', '-', ' ---', ' ', ' Last.'));

  assert.deepEqual(sideText(items, 'old'), {
    text: 'First. A dog ran the quay. Last.',
    spans: [
      { item: 0, start: 0, end: 6 },
      { item: 1, start: 7, end: 26 },
      { item: 3, start: 27, end: 32 },
    ],
  });
  assert.equal(sideText(items, 'new').text, 'First. Last.');
});

test('text selected in one paragraph quotes it on new, with the paragraph\'s lines', () => {
  const { fields } = selectionFields(townItems, town, [run(2, 'The  end')], git);

  assert.deepEqual(fields, { quote: 'The end', side: 'new', lines: { side: 'new', start: 6, end: 6 }, diffLines: [context(6, 6, 'The end.')] });
});

test('text selected across two items quotes both, a space between them, with both items\' lines', () => {
  const { fields } = selectionFields(townItems, town, [run(0, 'Title'), run(1, 'The town was '), run(1, 'tiny')], git);

  assert.deepEqual(fields, {
    quote: 'Title The town was tiny',
    side: 'new',
    lines: { side: 'new', start: 1, end: 4 },
    diffLines: [context(1, 1, '# Title'), removed(3, 'The town was small and'), added(3, 'The town was tiny and'), context(4, 4, 'quiet.')],
  });
});

test('deleted words selected with others are left out of a quote on new', () => {
  const runs = [run(1, 'The town was '), run(1, 'small', true), run(1, 'tiny'), run(1, ' and quiet.')];

  assert.deepEqual(selectionFields(townItems, town, runs, git).fields.quote, 'The town was tiny and quiet.');
});

test('only deleted words selected quote them on old, with the old lines', () => {
  const { fields } = selectionFields(townItems, town, [run(1, 'small', true)], git);

  assert.deepEqual([fields.quote, fields.side, fields.lines], ['small', 'old', { side: 'old', start: 3, end: 4 }]);
});

test('a removed block selected with a new one\'s text is left out, and selected alone is quoted on old', () => {
  const file = patch(' First.', ' ', '-A dog ran the quay.', '-', ' Last.');
  const items = proseOf(file);
  const mixed = selectionFields(items, file, [run(1, 'A dog', true), run(2, 'Last.')], git).fields;
  const alone = selectionFields(items, file, [run(1, 'ran the quay', true)], git).fields;

  assert.deepEqual([mixed.quote, mixed.side, mixed.diffLines], ['Last.', 'new', [context(5, 3, 'Last.')]]);
  assert.deepEqual([alone.quote, alone.side, alone.lines, alone.diffLines], ['ran the quay', 'old', { side: 'old', start: 3, end: 3 }, [removed(3, 'A dog ran the quay.')]]);
});

test('text selected in a table cell quotes it with its row\'s line', () => {
  const file = patch(' | Boat | Time |', ' |---|---|', ' | Night Mail | 22:05 |');
  const { fields } = selectionFields(proseOf(file), file, [run(1, 'Night Mail')], git);

  assert.deepEqual([fields.quote, fields.lines], ['Night Mail', { side: 'new', start: 3, end: 3 }]);
});

test('a selection without text, or only whitespace, refuses', () => {
  const refused = { refused: 'Select text to comment on it.' };

  assert.deepEqual([selectionFields(townItems, town, [], git), selectionFields(townItems, town, [run(1, ' \n ')], git)], [refused, refused]);
});

test('a selection in a block of 400 lines is taken, in one of 401 refused', () => {
  const block = (count) => patch(' ```', ...Array.from({ length: count - 2 }, (_, at) => ` line ${at}`), ' ```');
  const [fits, over] = [block(400), block(401)];

  assert.equal(selectionFields(proseOf(fits), fits, [run(0, 'line 3')], git).fields.diffLines.length, 400);
  assert.deepEqual(selectionFields(proseOf(over), over, [run(0, 'line 3')], git), { refused: 'Select at most 400 lines to comment on them.' });
});

test('a long selection\'s quote is cut at its last space before 1,000 code units', () => {
  const { fields } = selectionFields(townItems, town, [run(2, 'word '.repeat(300))], git);

  assert.equal(fields.quote, `${'word '.repeat(199)}word…`);
});

test('adjacent deleted and inserted words are one change', () => {
  assert.deepEqual(changesOf(townItems[1], 'changed'), [{ cell: null, start: 1, end: 3 }]);
});

test('deleted or inserted words apart from each other are separate changes', () => {
  const items = proseOf(patch('-The ferry pier built in 1974 was long.', '+The ferry pier rebuilt in 1981 was long.'));

  assert.deepEqual(changesOf(items[0], 'changed'), [
    { cell: null, start: 1, end: 3 },
    { cell: null, start: 4, end: 6 },
  ]);
});

test('a changed table row has each cell\'s changes', () => {
  const items = proseOf(patch(' | Boat | Time |', ' |---|---|', '-| Mail | 22:05 |', '+| Night Mail | 22:35 |'));

  assert.deepEqual(changesOf(items[1], 'changed'), [
    { cell: 0, start: 0, end: 1 },
    { cell: 1, start: 1, end: 3 },
  ]);
});

test('a removed or added block is one change, an unchanged one has none', () => {
  const items = proseOf(patch(' First.', ' ', '-A dog ran the quay.', '-', ' Last.', '+', '+At the top, the house.'));

  assert.deepEqual(items.map((item) => changesOf(item, 'changed')), [[], [{ whole: true }], [], [{ whole: true }]]);
});

test('an added or deleted file\'s blocks have no changes', () => {
  const file = patch('+A dog ran the quay.');

  assert.deepEqual([changesOf(proseOf(file)[0], 'added'), changesOf(proseOf(patch('-Gone.'))[0], 'removed')], [[], []]);
});

test('Undo this on a change inserting words asks to undo it, quoting the inserted words on new, with its block\'s lines', () => {
  const draft = changeDraft(townItems, town, 1, { cell: null, start: 1, end: 3 }, 'undo', git);

  assert.deepEqual(draft, {
    fields: {
      quote: 'tiny',
      side: 'new',
      lines: { side: 'new', start: 3, end: 4 },
      diffLines: [removed(3, 'The town was small and'), added(3, 'The town was tiny and'), context(4, 4, 'quiet.')],
    },
    text: 'Undo this change.',
  });
});

test('Keep this on a change only deleting words asks to keep it, quoting the deleted words on old', () => {
  const file = patch('-The town was very small.', '+The town was small.');
  const items = proseOf(file);
  const [change] = changesOf(items[0], 'changed');
  const { fields, text } = changeDraft(items, file, 0, change, 'keep', WORDS.plainWords);

  assert.deepEqual([fields.quote, fields.side, fields.lines, text], ['very', 'old', { side: 'old', start: 1, end: 1 }, 'Keep this change.']);
});

test('a change in a table cell quotes that cell\'s inserted words', () => {
  const file = patch(' | Boat | Time |', ' |---|---|', '-| Mail | 22:05 |', '+| Night Mail | 22:35 |');
  const { fields } = changeDraft(proseOf(file), file, 1, { cell: 1, start: 1, end: 3 }, 'undo', git);

  assert.deepEqual([fields.quote, fields.side], ['35', 'new']);
});

test('a removed block\'s change quotes its text on old, an added block\'s on new', () => {
  const file = patch(' First.', ' ', '-A dog ran the quay.', '-', ' Last.', '+', '+At the top, the house.');
  const items = proseOf(file);
  const gone = changeDraft(items, file, 1, { whole: true }, 'keep', git).fields;
  const added = changeDraft(items, file, 3, { whole: true }, 'undo', git).fields;

  assert.deepEqual(
    [gone.quote, gone.side, gone.lines, added.quote, added.side, added.lines],
    ['A dog ran the quay.', 'old', { side: 'old', start: 3, end: 3 }, 'At the top, the house.', 'new', { side: 'new', start: 5, end: 5 }],
  );
});

test('a change inserting an image alone has no quote and no side', () => {
  const file = patch('-A view of the quay.', '+A view of the quay. ![quay](b.png)');
  const items = proseOf(file);
  const [change] = changesOf(items[0], 'changed');
  const { fields } = changeDraft(items, file, 0, change, 'undo', git);

  assert.deepEqual(Object.keys(fields), ['lines', 'diffLines']);
});

const bells = patch(' The bell rang.', ' ', ' The bell rang.', ' ', ' Night fell.', ' ', ' Rain came.', ' ', ' The bell rang.');
const bellItems = proseOf(bells);
const onNew = (start, ...texts) => ({ lines: { side: 'new', start, end: start + texts.length - 1 }, diffLines: texts.map((text, at) => context(start + at, start + at, text)) });
const lineComment = (fields) => ({ key: 1, number: null, uncommitted: true, file: 'f.md', ...fields, text: 'Fix this.', reply: null });
const quoted = (quote, fields = {}) => lineComment({ quote, side: 'new', ...fields });
const found = (...ranges) => ({ state: 'found', ranges: ranges.map(([item, start, end]) => ({ item, start, end })) });

test('a quote is found in place in its item', () => {
  const { fields } = selectionFields(townItems, town, [run(1, 'tiny and quiet')], git);

  assert.deepEqual(locateQuote(townItems, town, quoted(fields.quote, fields)), found([1, 13, 27]));
});

test('a quote is found where its lines moved to', () => {
  const { fields } = selectionFields(townItems, town, [run(2, 'end')], git);
  const later = patch(' # Title', '+', '+A new start.', ' ', ' The town was tiny and', ' quiet.', ' ', ' The end.');

  assert.deepEqual(locateQuote(proseOf(later), later, quoted(fields.quote, fields)), found([3, 4, 7]));
});

test('a quote is found in the items holding its lines before the nearest match elsewhere', () => {
  const comment = quoted('The bell rang.', onNew(5, 'Night fell.', '', 'Rain came.', '', 'The bell rang.'));

  assert.deepEqual(locateQuote(bellItems, bells, comment), found([4, 0, 14]));
});

test('a quote whose lines are gone is found at the match nearest its first line, the earlier of two as near', () => {
  const near = quoted('The bell rang.', onNew(8, 'Gone.'));
  const between = quoted('The bell rang.', onNew(6, 'Gone.'));

  assert.deepEqual([locateQuote(bellItems, bells, near), locateQuote(bellItems, bells, between)], [found([4, 0, 14]), found([1, 0, 14])]);
});

test('a quote spanning two items has a range in each', () => {
  assert.deepEqual(locateQuote(bellItems, bells, quoted('fell. Rain', onNew(5, 'Night fell.'))), found([2, 6, 11], [3, 0, 4]));
});

test('a quote on old is found among old words only', () => {
  const comment = quoted('was small and', { side: 'old', lines: { side: 'old', start: 3, end: 4 } });

  assert.deepEqual([locateQuote(townItems, town, comment), locateQuote(townItems, town, { ...comment, side: 'new' })], [found([1, 9, 22]), { state: 'changedSince' }]);
});

test('on another version a quote is found at its first match on new, whatever its side', () => {
  const comment = quoted('The bell rang.', { side: 'old', ...onNew(9, 'The bell rang.') });

  assert.deepEqual(locateQuote(bellItems, bells, comment, { elsewhere: true }), found([0, 0, 14]));
});

test('a cut quote is found by its text before the "…"', () => {
  assert.deepEqual(locateQuote(bellItems, bells, quoted('Rain ca…', onNew(7, 'Gone.'))), found([3, 0, 7]));
});

test('a quote is matched exactly, case counting, and changed since when it isn\'t found', () => {
  assert.deepEqual(locateQuote(bellItems, bells, quoted('the bell rang.', onNew(1, 'The bell rang.'))), { state: 'changedSince' });
});

test('a prose file\'s comments go beside the item holding their quote or lines, in order, or at the top', () => {
  const onFile = lineComment({ key: 1 });
  const end = quoted('end.', { key: 2, ...onNew(6, 'The end.') });
  const diffLines = [added(3, 'The town was tiny and'), context(4, 4, 'quiet.')];
  const line = lineComment({ key: 3, lines: { side: 'new', start: 3, end: 4 }, diffLines });
  const onPage = quoted('The end.', { key: 4, page: '/index.html' });
  const gone = quoted('Not here.', { key: 5, ...onNew(6, 'The end.') });
  const outdated = { ...line, key: 6, diffLines: [added(3, 'Something else')] };
  const title = quoted('Title', { key: 7, ...onNew(1, '# Title') });
  const placed = placeProseComments(townItems, town, [onFile, end, line, onPage, gone, outdated, title], true);

  assert.deepEqual(placed.top, [
    { comment: onFile, located: { state: 'file' } },
    { comment: onPage, located: { state: 'page' } },
    { comment: gone, located: { state: 'changedSince' } },
    { comment: outdated, located: { state: 'outdated' } },
  ]);
  assert.deepEqual(placed.beside, [
    { comment: end, located: found([2, 4, 8]), item: 2, ranges: [{ item: 2, start: 4, end: 8 }] },
    { comment: line, located: { state: 'inPlace', lines: line.lines }, item: 1, ranges: [] },
    { comment: title, located: found([0, 0, 5]), item: 0, ranges: [{ item: 0, start: 0, end: 5 }] },
  ]);
});

test('a comment from an older version goes beside the item holding its quote on new, after the file\'s own, or at the top changed since', () => {
  const own = quoted('end.', { key: 1, ...onNew(6, 'The end.') });
  const older = quoted('was tiny', { key: 2, side: 'old', commit: 'b'.repeat(40), ...onNew(9, 'Gone.') });
  const rewritten = quoted('was small', { key: 3, commit: 'b'.repeat(40), ...onNew(3, 'The town was small and') });
  const placed = placeProseComments(townItems, town, [own], true, [older, rewritten]);

  assert.deepEqual(placed.top, [{ comment: rewritten, located: { state: 'changedSince' }, elsewhere: true }]);
  assert.deepEqual(placed.beside, [
    { comment: own, located: found([2, 4, 8]), item: 2, ranges: [{ item: 2, start: 4, end: 8 }] },
    { comment: older, located: found([1, 9, 17]), item: 1, ranges: [{ item: 1, start: 9, end: 17 }], elsewhere: true },
  ]);
});

test('a quote over two items goes beside the first', () => {
  const { beside } = placeProseComments(bellItems, bells, [quoted('fell. Rain', onNew(5, 'Night fell.'))], true);

  assert.deepEqual(beside.map(({ item }) => item), [2]);
});

function codePatch(path, ...lines) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  return parsePatch([`diff --git a/${path} b/${path}`, `--- a/${path}`, `+++ b/${path}`, `@@ -1,${oldCount} +1,${newCount} @@`, ...lines, ''].join('\n'))[0];
}

// rows: 0 unchanged text, 1 code, 2–3 changed text, 4 code, 5 removed text, 6 code, 7 added text
const code = codePatch(
  'a.js',
  ' const a = "Hello there.";',
  ' const n = 1;',
  '-const b = "Your cover ends soon.";',
  '+const b = "Your cover renews soon.";',
  ' let x = 2;',
  '-const c = "Gone for good now.";',
  ' const m = 2;',
  '+const d = "Brand new text here.";',
);
const codeItems = proseDiff(code, 'code', 'a.js').items;
const renews = 'const b = "Your cover renews soon.";';

test('the item showing a row is the unchanged, changed, removed or added item whose rows hold it, and none for a row between items', () => {
  assert.deepEqual(codeItems.map((item) => item.kind), ['unchanged', 'changed', 'removed', 'added']);
  assert.deepEqual([0, 1, 2, 3, 4, 5, 6, 7, 8].map((row) => itemShowingRow(codeItems, row)), [0, null, 1, 1, null, 2, null, 3, null]);
});

test('with exact, a line comment on a text\'s line goes beside its item, and one on code between texts to the top with its lines', () => {
  const onText = lineComment({ key: 1, lines: { side: 'new', start: 3, end: 3 }, diffLines: [added(3, renews)] });
  const onCode = lineComment({ key: 2, lines: { side: 'new', start: 4, end: 4 }, diffLines: [context(4, 4, 'let x = 2;')] });
  const placed = placeProseComments(codeItems, code, [onText, onCode], true, [], { exact: true });

  assert.deepEqual(placed.top, [{ comment: onCode, located: { state: 'inPlace', lines: onCode.lines } }]);
  assert.deepEqual(placed.beside, [{ comment: onText, located: { state: 'inPlace', lines: onText.lines }, item: 1, ranges: [] }]);
});

test('with exact, an outdated line comment goes to the top, and a quote is found as without it', () => {
  const outdated = lineComment({ key: 1, lines: { side: 'new', start: 3, end: 3 }, diffLines: [added(3, 'Something else')] });
  const onQuote = quoted('renews soon', { key: 2, lines: { side: 'new', start: 3, end: 3 }, diffLines: [added(3, renews)] });
  const exact = placeProseComments(codeItems, code, [outdated, onQuote], true, [], { exact: true });

  assert.deepEqual(exact.top, [{ comment: outdated, located: { state: 'outdated' } }]);
  assert.deepEqual(exact, placeProseComments(codeItems, code, [outdated, onQuote], true));
  assert.deepEqual(exact.beside.map(({ comment, item }) => [comment.key, item]), [[2, 1]]);
});

test('without exact, a line comment on code between texts goes beside the nearest item before', () => {
  const onCode = lineComment({ lines: { side: 'new', start: 4, end: 4 }, diffLines: [context(4, 4, 'let x = 2;')] });
  const placed = placeProseComments(codeItems, code, [onCode], true);

  assert.deepEqual([placed.top, placed.beside.map(({ item }) => item)], [[], [1]]);
});

test('the app set\'s Friendlier renewal reminder: a note on the reminder\'s line is under its text, and one on the date\'s code is under none', () => {
  const app = loadFixtures('app');
  const path = 'ios/PetCover/RenewalView.swift';
  const file = findPatch(parsePatch(recordedDiff(app, 'Friendlier renewal reminder', path, { full: true }).diff), path);
  const { items } = proseDiff(file, 'code', path);
  const notes = loadFixtures('app-notes').notes.filter((note) => note.file === path);
  const { top, under } = placeNotes(file, notes, true);
  const shown = [...under].map(([key, entries]) => [entries[0].note.text, itemShowingRow(items, Number(key.split(':')[1]))]);
  const reminder = items.findIndex((item) => item.kind === 'changed' && itemText(item, 'new').startsWith('Good news:'));

  assert.deepEqual(top, []);
  assert.deepEqual(shown, [
    ['The reminder now leads with the good news.', reminder],
    ['The date now comes from the plan, not the phone\'s clock.', null],
  ]);
});

test('cards far enough apart sit at their anchors, at least the gap below each other', () => {
  const tops = stackCards([
    { key: 1, anchor: 0, height: 50 },
    { key: 2, anchor: 58, height: 20 },
    { key: 3, anchor: 200, height: 20 },
  ]);

  assert.deepEqual([...tops], [[1, 0], [2, 58], [3, 200]]);
});

test('a card that would overlap the card above, or come within the gap, sits the gap below it', () => {
  const tops = stackCards([
    { key: 1, anchor: 0, height: 50 },
    { key: 2, anchor: 30, height: 20 },
    { key: 3, anchor: 80, height: 10 },
  ]);

  assert.deepEqual([...tops], [[1, 0], [2, 58], [3, 86]]);
});

test('cards stack by anchor, those at the same anchor in the caller\'s order, with the gap given', () => {
  const tops = stackCards(
    [
      { key: 2, anchor: 40, height: 10 },
      { key: null, anchor: 40, height: 30 },
      { key: 1, anchor: 10, height: 10 },
    ],
    4,
  );

  assert.deepEqual([...tops], [[1, 10], [2, 40], [null, 54]]);
});

test('the book\'s Tighten the opening chapter: a quote from its changed paragraph is found again there, on new and on old', () => {
  const path = 'chapters/01-arrival.md';
  const file = findPatch(parsePatch(recordedDiff(loadFixtures('book'), 'Tighten the opening chapter', path, { full: true }).diff), path);
  const { items } = proseDiff(file, 'markdown');
  const runs = items[2].segments.map(({ op, runs: parts }) => run(2, parts.map((part) => part.text).join(''), op === 'delete'));
  const onNew = selectionFields(items, file, runs, git).fields;
  const onOld = selectionFields(items, file, runs.filter((selected) => selected.deleted), git).fields;
  const shown = ({ ranges: [range] }, side) => itemText(items[range.item], side).slice(range.start, range.end);

  assert.match(onNew.quote, /^The town was smaller than her mother had promised, a row of slate-grey houses/);
  assert.equal(shown(locateQuote(items, file, quoted(onNew.quote, onNew)), 'new'), onNew.quote);
  assert.deepEqual([onOld.quote, onOld.side], ['described it', 'old']);
  assert.deepEqual(locateQuote(items, file, quoted(onOld.quote, onOld)).ranges.map(({ item }) => item), [2]);
});

const word = { word: true };
const docxFile = { path: 'policy/wording.docx', binary: true, submodule: false, hunks: [] };
const paragraph = (number, ...runs) => ({
  type: 'paragraph', runs: runs.map((text) => (typeof text === 'string' ? { text } : text)), containers: [], paragraph: number,
});
const leaves = (...texts) => texts.map((text, at) => paragraph(at + 1, text));
const lined = (list) => list.map((leaf, at) => ({ ...leaf, lines: [at + 1, at + 1] }));
const wordItems = (old, updated) => leafDiff(old && lined(old), updated && lined(updated)).items;
const picture = (name, crc) => ({ text: name, image: { src: `word/media/${name}.png`, title: null, crc } });
const wordComment = (fields) => ({
  key: 1, number: null, uncommitted: true, file: 'policy/wording.docx', side: 'new', ...fields, text: 'Fix this.', reply: null,
});
const wordItemOf = (items, side, start) => items.findIndex((item) => itemText(item, side)?.startsWith(start));

// the changed paragraph is the 4th on old and the 3rd on new, after a removed one
const harbour = wordItems(leaves('Title', 'A dog ran the quay.', 'Gulls called.', 'The town was small and quiet.', 'The end.'),
  leaves('Title', 'Gulls called.', 'The town was tiny and quiet.', 'The end.'));
const townAt = wordItemOf(harbour, 'new', 'The town');

test('in a Word document, text selected in one paragraph quotes it with its paragraph on new and no lines', () => {
  const { fields } = selectionFields(harbour, docxFile, [run(townAt, 'tiny and quiet')], git, word);

  assert.deepEqual(fields, { quote: 'tiny and quiet', side: 'new', paragraph: 3 });
});

test('in a Word document, text selected across two paragraphs gives the first one\'s paragraph', () => {
  const endAt = wordItemOf(harbour, 'new', 'The end');
  const { fields } = selectionFields(harbour, docxFile, [run(townAt, 'quiet.'), run(endAt, 'The end')], git, word);

  assert.deepEqual(fields, { quote: 'quiet. The end', side: 'new', paragraph: 3 });
});

test('in a Word document, deleted words alone quote them on old with the old paragraph', () => {
  const dogAt = wordItemOf(harbour, 'old', 'A dog');
  const changed = selectionFields(harbour, docxFile, [run(townAt, 'small', true)], git, word).fields;
  const removed = selectionFields(harbour, docxFile, [run(dogAt, 'A dog ran', true)], git, word).fields;

  assert.deepEqual([changed, removed], [{ quote: 'small', side: 'old', paragraph: 4 }, { quote: 'A dog ran', side: 'old', paragraph: 2 }]);
});

test('in a Word document, a selection over more than 400 paragraphs isn\'t refused', () => {
  const texts = Array.from({ length: 450 }, (_, at) => `Line ${at}.`);
  const items = wordItems(leaves(...texts), leaves(...texts));
  const { fields } = selectionFields(items, docxFile, texts.map((text, at) => run(at, text)), git, word);

  assert.deepEqual([fields.side, fields.paragraph, fields.lines, fields.quote.endsWith('…')], ['new', 1, undefined, true]);
});

test('in a Word document, a change\'s draft quotes its text with its side and paragraph, and one of pictures alone has neither quote nor lines', () => {
  const [change] = changesOf(harbour[townAt], 'changed');
  const items = wordItems([paragraph(1, 'See ', picture('logo', 1), ' here.')], [paragraph(1, 'See ', picture('mark', 2), ' here.')]);
  const [swap] = changesOf(items[0], 'changed');

  assert.deepEqual(changeDraft(harbour, docxFile, townAt, change, 'undo', git, word), {
    fields: { quote: 'tiny', side: 'new', paragraph: 3 },
    text: 'Undo this change.',
  });
  assert.deepEqual(changeDraft(items, docxFile, 0, swap, 'keep', git, word), { fields: { side: 'new', paragraph: 1 }, text: 'Keep this change.' });
});

test('in a Word document, a removed paragraph\'s change is on old with its old paragraph', () => {
  const dogAt = wordItemOf(harbour, 'old', 'A dog');
  const { fields } = changeDraft(harbour, docxFile, dogAt, { whole: true }, 'keep', git, word);

  assert.deepEqual(fields, { quote: 'A dog ran the quay.', side: 'old', paragraph: 2 });
});

test('in a Word document, a quote is found at the match whose paragraph is nearest its own, the earlier of two as near', () => {
  const items = wordItems(null, leaves('The bell rang.', 'Night fell.', 'The bell rang.', 'Rain came.', 'Wind rose.', 'The bell rang.'));
  const at = (paragraphNumber) => locateQuote(items, docxFile, wordComment({ quote: 'The bell rang.', paragraph: paragraphNumber })).ranges[0].item;

  assert.deepEqual([at(1), at(3), at(5), at(2)], [0, 2, 5, 0]);
});

test('in a Word document, a paragraph comment without a quote goes beside the item of its paragraph, else to the top changed since', () => {
  const onPicture = wordComment({ key: 1, paragraph: 3 });
  const onOld = wordComment({ key: 2, paragraph: 4, side: 'old' });
  const gone = wordComment({ key: 3, paragraph: 9 });
  const placed = placeProseComments(harbour, docxFile, [onPicture, onOld, gone], false);

  assert.deepEqual(placed.top, [{ comment: gone, located: { state: 'changedSince' } }]);
  assert.deepEqual(placed.beside.map(({ comment, item, ranges }) => [comment.key, item, ranges]), [
    [1, townAt, []],
    [2, townAt, []],
  ]);
});

test('in a Word document, file comments go to the top and quoted comments beside their quote', () => {
  const onFile = wordComment({ key: 1 });
  const onQuote = wordComment({ key: 2, quote: 'tiny', paragraph: 3 });
  const placed = placeProseComments(harbour, docxFile, [onFile, onQuote], false);

  assert.deepEqual(placed.top.map(({ comment }) => comment.key), [1]);
  assert.deepEqual(placed.beside.map(({ comment, item, ranges }) => [comment.key, item, ranges]), [[2, townAt, [{ item: townAt, start: 13, end: 17 }]]]);
});

const office = loadFixtures('office');
const wording = (bytes) => readDocx(bytes);

test('the office set\'s Tighten the dental cover wording: a quote from the tightened paragraph is found in its diff and on the working tree', async () => {
  const path = 'policy/wording.docx';
  const tightened = wordDiff(await wording(recordedContent(office, 'Start the office files', path)),
    await wording(recordedContent(office, 'Tighten the dental cover wording', path))).prose.items;
  const at = wordItemOf(tightened, 'new', 'We cover dental treatment');
  const inserted = tightened[at].segments.find(({ op }) => op === 'insert').runs.map((part) => part.text).join('');
  const { fields } = selectionFields(tightened, docxFile, [run(at, inserted)], git, word);
  const comment = wordComment({ ...fields, uncommitted: undefined, commit: 'b'.repeat(40) });
  const working = wordDiff(await wording(recordedContent(office, 'Fix the claim form\'s address', path)),
    await wording(new Uint8Array(Buffer.from(recorded(office, 'content', { path }).content, 'base64')))).prose.items;
  const located = locateQuote(working, docxFile, comment, { elsewhere: true });

  assert.deepEqual([fields.quote, fields.side, fields.paragraph, fields.lines], ['or a broken tooth', 'new', tightened[at].new.paragraph, undefined]);
  assert.deepEqual(locateQuote(tightened, docxFile, comment).ranges.map(({ item }) => item), [at]);
  assert.equal(itemText(working[located.ranges[0].item], 'new').slice(located.ranges[0].start, located.ranges[0].end), 'or a broken tooth');
});

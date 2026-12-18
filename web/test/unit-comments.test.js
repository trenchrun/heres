import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { notebookDiff } from '../js/notebook-diff.js';
import { parseLog } from '../js/parse.js';
import { pdfDiff, readPdf } from '../js/pdf-diff.js';
import { readPptx } from '../js/pptx.js';
import { lineFields } from '../js/review.js';
import { settingsDiff } from '../js/settings-diff.js';
import { slidesDiff } from '../js/slides-diff.js';
import { textPatch } from '../js/text-patch.js';
import { placeUnitComments, settingChanges, settingDraft, unitFields, unitSelectionFields, unitsOf } from '../js/unit-comments.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded, recordedContent, recordedDiff } from './helpers.js';

const plain = WORDS.plainWords;
const git = WORDS.gitTerms;
const data = loadFixtures('data');
const office = loadFixtures('office');
const BINARY = { oldPath: 'f', newPath: 'f', oldMode: null, newMode: null, binary: true, submodule: false, hunks: [] };

const text = (value) => (value === undefined ? '' : `${JSON.stringify(value, null, 2)}\n`);
const withPaths = (file, oldValue, newValue, path) => ({
  ...file, oldPath: oldValue === undefined ? null : path, newPath: newValue === undefined ? null : path,
});

function settings(oldValue, newValue) {
  const file = withPaths(textPatch(text(oldValue), text(newValue)), oldValue, newValue, 'a.json');
  return { file, view: { kind: 'settings', settings: settingsDiff(file, 'a.json') } };
}

const ipynb = (cells) => (cells === undefined ? undefined : { cells, metadata: {}, nbformat: 4, nbformat_minor: 5 });
const code = (id, source, outputs = []) => ({ cell_type: 'code', execution_count: 1, ...(id === null ? {} : { id }), metadata: {}, outputs, source });
const stream = (value) => ({ output_type: 'stream', name: 'stdout', text: value });

function notebook(oldCells, newCells) {
  const [before, after] = [ipynb(oldCells), ipynb(newCells)];
  const file = withPaths(textPatch(text(before), text(after)), before, after, 'a.ipynb');
  return { file, view: { kind: 'notebook', notebook: notebookDiff(file) } };
}

const leaves = (texts) => texts.map((value, index) => ({ type: 'paragraph', runs: [{ text: value }], containers: [], lines: [index + 1, index + 1],
  paragraph: index + 1 }));
const slide = (texts, notes = []) => ({ hidden: false, content: leaves(texts), notes: leaves(notes) });
const deck = (slides) => slides && { slides: slides.map((entry, index) => ({ position: index + 1, id: `${256 + index}`, ...entry })), pkg: null };
const slides = (oldSlides, newSlides) => ({ kind: 'slides', slides: slidesDiff(deck(oldSlides), deck(newSlides)) });

const page = (value, seed = 1) => ({ width: 612, height: 792, text: value, fingerprint: seed.toString(16).padStart(64, '0') });
const pdf = (oldPages, newPages) => ({ kind: 'pdf', pdf: pdfDiff(oldPages, newPages) });

const run = (item, value, deleted = false) => ({ item, deleted, text: value });
const comment = (key, fields) => ({ key, number: null, commit: 'abc1234', file: 'f', ...fields, text: 'Check this.', reply: null });
const top = (placed) => placed.top.map(({ comment: { key }, located }) => [key, located.state]);
const under = (placed) => [...placed.under].map(([at, entries]) => [at, entries.map(({ comment: { key }, located }) => [key, located.state])]);

const plans = settings(
  { plans: [{ id: 'a', price: 1 }, { id: 'b', price: 2 }, { id: 'c', price: 3 }], gone: true },
  { plans: [{ id: 'b', price: 5 }, { id: 'a', price: 1 }] },
);

test('units are a settings view\'s entries, and a notebook\'s, a deck\'s or a PDF\'s items', () => {
  const cells = notebook([code('a', 'x')], [code('a', 'y')]);
  const deckView = slides([slide(['Cover'])], [slide(['Cover']), slide(['End'])]);
  const pages = pdf([page('One')], [page('Two', 2)]);

  assert.equal(unitsOf(plans.view), plans.view.settings.entries);
  assert.equal(unitsOf(cells.view), cells.view.notebook.items);
  assert.equal(unitsOf(deckView), deckView.slides.items);
  assert.equal(unitsOf(pages), pages.pdf.items);
  assert.throws(() => unitsOf({ kind: 'table' }), /expected a settings, notebook, slides or pdf view/);
});

test('a setting\'s fields take each list position on its side: a moved item\'s new one, a removed item\'s old one', () => {
  const { file, view } = plans;
  const [moved, removed, gone] = view.settings.entries;

  assert.deepEqual(unitsOf(view).map((entry) => entry.op), ['changed', 'removed', 'removed']);
  assert.deepEqual(unitFields(view, file, 0), { fields: { setting: ['plans', 0, 'price'], side: 'new', ...lineFields(file, moved.rows, 'new') } });
  assert.deepEqual(unitFields(view, file, 0, 'old').fields.setting, ['plans', 1, 'price']);
  assert.deepEqual(unitFields(view, file, 1), { fields: { setting: ['plans', 2], side: 'old', ...lineFields(file, removed.rows, 'old') } });
  assert.deepEqual(unitFields(view, file, 2).fields, { setting: ['gone'], side: 'old', lines: { side: 'old', start: 16, end: 16 }, diffLines: [
    { kind: '-', old: 16, new: null, text: '  "gone": true' },
  ] });
});

test('a setting whose path is the document\'s root gives only its lines, and over 400 lines is a file comment', () => {
  const scalar = settings(1, 2);
  const list = settings(Array.from({ length: 500 }, (_, index) => index), 'none');

  assert.deepEqual(unitFields(scalar.view, scalar.file, 0), { fields: lineFields(scalar.file, scalar.view.settings.entries[0].rows, 'new') });
  assert.deepEqual(unitFields(scalar.view, scalar.file, 0).fields.lines, { side: 'new', start: 1, end: 1 });
  assert.deepEqual(unitFields(list.view, list.file, 0), { fields: {} });
});

test('a notebook cell\'s fields: its number and id on its side, and its lines', () => {
  const { file, view } = notebook(
    [code(null, 'a = 1'), code(null, 'b = 2'), code(null, 'c = 3')],
    [code(null, 'z = 0'), code(null, 'a = 1'), code(null, 'b = 3')],
  );
  const ids = notebook([code('one', 'x'), code('two', 'gone')], [code('one', 'x2')]);
  const items = unitsOf(view);

  assert.deepEqual(items.map((item) => [item.kind, item.numbers.old, item.numbers.new]), [
    ['added', null, 1], ['unchanged', 1, 2], ['changed', 2, 3], ['removed', 3, null],
  ]);
  assert.deepEqual(unitFields(view, file, 2), { fields: { cell: 3, side: 'new', ...lineFields(file, items[2].rows, 'new') } });
  assert.deepEqual(unitFields(view, file, 2, 'old').fields.cell, 2);
  assert.deepEqual(unitFields(view, file, 3).fields.cell, 3);
  assert.equal(unitFields(view, file, 3).fields.side, 'old');
  assert.deepEqual(unitFields(ids.view, ids.file, 0).fields.cellId, 'one');
  assert.deepEqual([unitFields(ids.view, ids.file, 1).fields.cell, unitFields(ids.view, ids.file, 1).fields.cellId], [2, 'two']);
  assert.equal('cellId' in unitFields(view, file, 2).fields, false);
});

test('a slide\'s fields are its position on its side, and a page\'s its index plus 1: an added page on new, a removed one on old', () => {
  const deckView = slides([slide(['Cover']), slide(['Plans', 'Basic from £10']), slide(['End'])],
    [slide(['Intro']), slide(['Cover']), slide(['Plans', 'Basic from £12']), slide(['End'])]);
  const pages = pdf([page('Cover', 1), page('Old prices', 2), page('Contact', 3)], [page('Cover', 1), page('New offer', 4), page('Contact', 3)]);

  assert.deepEqual(unitsOf(deckView).map((item) => item.kind), ['added', 'unchanged', 'changed', 'unchanged']);
  assert.deepEqual(unitFields(deckView, BINARY, 2), { fields: { slide: 3, side: 'new' } });
  assert.deepEqual(unitFields(deckView, BINARY, 2, 'old'), { fields: { slide: 2, side: 'old' } });
  assert.deepEqual(unitFields(deckView, BINARY, 0), { fields: { slide: 1, side: 'new' } });
  assert.deepEqual(unitsOf(pages).map((item) => item.kind), ['unchanged', 'removed', 'added', 'unchanged']);
  assert.deepEqual(unitFields(pages, BINARY, 1), { fields: { pdfPage: 2, side: 'old' } });
  assert.deepEqual(unitFields(pages, BINARY, 2), { fields: { pdfPage: 2, side: 'new' } });
  assert.deepEqual(unitFields(pages, BINARY, 3), { fields: { pdfPage: 3, side: 'new' } });
});

test('a unit not on the side asked for throws, naming the side', () => {
  const pages = pdf([page('Cover', 1), page('Old', 2)], [page('Cover', 1)]);

  assert.throws(() => unitFields(pages, BINARY, 1, 'new'), /isn't on the new side/);
});

test('text selected in one setting comments on it, without a quote', () => {
  const { file, view } = plans;

  assert.deepEqual(unitSelectionFields(view, file, [run(0, 'price'), run(0, '5')], plain), unitFields(view, file, 0));
  assert.deepEqual(unitSelectionFields(view, file, [run(0, '2', true)], plain), unitFields(view, file, 0, 'old'));
});

test('text selected across settings comments on their closest common group, with all their lines', () => {
  const { file, view } = settings({ a: { x: 1, y: 2 }, z: 1 }, { a: { x: 3, y: 4 }, z: 2 });
  const [x, y] = view.settings.entries;

  assert.deepEqual(unitSelectionFields(view, file, [run(0, '3'), run(1, 'y')], plain), {
    fields: { setting: ['a'], side: 'new', ...lineFields(file, [...x.rows, ...y.rows], 'new') },
  });
  assert.deepEqual(unitSelectionFields(view, file, [run(1, '4'), run(2, 'z')], plain), { refused: plain.review.selectSettings });
  assert.equal(plain.review.selectSettings, 'Select one setting, or settings in one group, to comment on them.');
  assert.deepEqual(unitSelectionFields(view, file, [run(1, '4'), run(2, 'z')], git), { refused: git.review.selectSettings });
});

test('settings in one list item share it by its position on the side', () => {
  const { file, view } = plans;
  const moved = settings({ list: [{ id: 'q', a: 1, b: 1 }, { id: 'p', a: 1, b: 1 }] }, { list: [{ id: 'p', a: 2, b: 2 }, { id: 'q', a: 1, b: 1 }] });

  assert.deepEqual(unitSelectionFields(moved.view, moved.file, [run(0, '2'), run(1, '2')], plain).fields.setting, ['list', 0]);
  assert.deepEqual(unitSelectionFields(moved.view, moved.file, [run(0, '1', true), run(1, '1', true)], plain).fields.setting, ['list', 1]);
  assert.deepEqual(unitSelectionFields(view, file, [run(0, '2', true), run(1, '3', true)], plain).fields.setting, ['plans']);
});

test('text selected in one notebook cell, slide or page comments on it with the quote; deleted text alone on old', () => {
  const cells = notebook([code('t', 'total = 10'), code('u', 'x')], [code('n', 'print(1)'), code('t', 'total = 12', [stream('12\n')]), code('u', 'x')]);
  const deckView = slides([slide(['Cover']), slide(['Plans', 'Basic from £10'])], [slide(['Intro']), slide(['Cover']), slide(['Plans', 'Basic from £12'])]);
  const pages = pdf([page('Cover', 1), page('Cats from £12 a month.', 2)], [page('Cover', 1), page('Cats from £14 a month.', 3)]);

  assert.deepEqual(unitSelectionFields(cells.view, cells.file, [run(1, 'total = '), run(1, '10', true), run(1, '12')], plain), {
    fields: { ...unitFields(cells.view, cells.file, 1).fields, quote: 'total = 12' },
  });
  assert.deepEqual(unitSelectionFields(cells.view, cells.file, [run(1, '10', true)], plain), {
    fields: { ...unitFields(cells.view, cells.file, 1, 'old').fields, quote: '10' },
  });
  assert.deepEqual(unitSelectionFields(cells.view, cells.file, [run(1, '10', true)], plain).fields.cell, 1);
  assert.deepEqual(unitSelectionFields(deckView, BINARY, [run(2, '£10', true)], plain), { fields: { slide: 2, side: 'old', quote: '£10' } });
  assert.deepEqual(unitSelectionFields(deckView, BINARY, [run(2, 'Basic  from\n'), run(2, '£10', true), run(2, '£12')], plain), {
    fields: { slide: 3, side: 'new', quote: 'Basic from £12' },
  });
  assert.deepEqual(unitSelectionFields(pages, BINARY, [run(1, 'Cats from £14')], plain), { fields: { pdfPage: 2, side: 'new', quote: 'Cats from £14' } });
});

test('text selected across cells, slides or pages is refused, and so is a selection without text', () => {
  const cells = notebook([code('a', 'x')], [code('a', 'x'), code('b', 'y')]);
  const deckView = slides([slide(['Cover'])], [slide(['Cover']), slide(['End'])]);
  const pages = pdf([page('One', 1)], [page('One', 1), page('Two', 2)]);

  for (const words of [plain, git]) {
    assert.deepEqual(unitSelectionFields(cells.view, cells.file, [run(0, 'x'), run(1, 'y')], words), { refused: words.review.selectInCell });
    assert.deepEqual(unitSelectionFields(deckView, BINARY, [run(0, 'Cover'), run(1, 'End')], words), { refused: words.review.selectInSlide });
    assert.deepEqual(unitSelectionFields(pages, BINARY, [run(0, 'One'), run(1, 'Two')], words), { refused: words.review.selectInPage });
    assert.deepEqual(unitSelectionFields(pages, BINARY, [run(0, ' \n ')], words), { refused: words.review.selectText });
    assert.deepEqual(unitSelectionFields(plans.view, plans.file, [], words), { refused: words.review.selectText });
  }
  assert.equal(plain.review.selectInSlide, 'Select text within one slide to comment on it.');
});

test('blank text in a neighbouring unit doesn\'t widen a selection', () => {
  const deckView = slides([slide(['Cover'])], [slide(['Cover']), slide(['End'])]);

  assert.deepEqual(unitSelectionFields(deckView, BINARY, [run(0, 'Cover'), run(1, '\n')], plain), { fields: { slide: 1, side: 'new', quote: 'Cover' } });
});

test('every setting of a changed file offers Undo this and Keep this, none in an added file or a formatting-only change', () => {
  const added = settings(undefined, { a: 1 });
  const formatting = { file: null, view: { kind: 'settings', settings: { whole: true, status: 'changed', formattingOnly: true, entries: [], counts: {} } } };

  assert.deepEqual(unitsOf(plans.view).map((_, at) => settingChanges(plans.view, at)), [true, true, true]);
  assert.deepEqual([settingChanges(added.view, 0), settingChanges(formatting.view, 0)], [false, false]);
});

test('a setting\'s draft: its fields on its own side, and the text in each vocabulary', () => {
  const { file, view } = plans;

  for (const words of [plain, git]) {
    assert.deepEqual(settingDraft(view, file, 0, 'undo', words), { fields: unitFields(view, file, 0).fields, text: words.review.undoChange });
    assert.deepEqual(settingDraft(view, file, 1, 'keep', words), { fields: unitFields(view, file, 1).fields, text: words.review.keepChange });
  }
  assert.equal(settingDraft(view, file, 1, 'keep', plain).fields.side, 'old');
});

test('placement: file comments and outdated or unknown lines at the top; line comments under the unit of their last row, or at the top in no entry', () => {
  const { file, view } = settings({ a: { x: 1 }, b: 1 }, { a: { x: 2 }, b: 2 });
  const brace = lineFields(file, [file.hunks[0].lines.findIndex((line) => line.newLine === 1)], 'new');
  const onB = lineFields(file, view.settings.entries[1].rows, 'new');
  const stale = { ...onB, diffLines: onB.diffLines.map((line) => ({ ...line, text: `${line.text} ` })) };
  const comments = [comment(1, {}), comment(2, onB), comment(3, stale), comment(4, brace), comment(5, unitFields(view, file, 0).fields)];
  const placed = placeUnitComments(view, file, comments, true);

  assert.deepEqual(top(placed), [[1, 'file'], [3, 'outdated'], [4, 'inPlace']]);
  assert.deepEqual(under(placed), [[1, [[2, 'inPlace']]], [0, [[5, 'inPlace']]]]);
  assert.deepEqual(top(placeUnitComments(view, file, comments.slice(1, 2), false)), [[2, 'unknown']]);
});

test('placement: a cell\'s comment follows its lines when moved, under the cell holding their last row', () => {
  const before = notebook([code('a', 'x = 1'), code('b', 'y = 1')], [code('a', 'x = 2'), code('b', 'y = 1')]);
  const fields = unitFields(before.view, before.file, 0).fields;
  const after = notebook([code('z', 'w'), code('a', 'x = 1'), code('b', 'y = 1')], [code('z', 'w'), code('a', 'x = 2'), code('b', 'y = 1')]);
  const placed = placeUnitComments(after.view, after.file, [comment(1, fields)], true);

  assert.deepEqual(under(placeUnitComments(before.view, before.file, [comment(1, fields)], true)), [[0, [[1, 'inPlace']]]]);
  assert.deepEqual(under(placed), [[1, [[1, 'moved']]]]);
});

test('placement: a place without lines is found on its side: a setting by path, a cell by id or number, a slide by position, a page by index', () => {
  const cells = notebook([code('a', 'x'), code('b', 'y')], [code('n', 'new'), code('a', 'x2'), code('b', 'y')]);
  const numbered = notebook([code(null, 'x'), code(null, 'y')], [code(null, 'x'), code(null, 'y'), code(null, 'z')]);
  const deckView = slides([slide(['Cover']), slide(['Plans'])], [slide(['Intro']), slide(['Cover']), slide(['Plans'])]);
  const pages = pdf([page('One', 1), page('Two', 2)], [page('One', 1), page('Three', 3)]);
  const at = (view, file, fields) => under(placeUnitComments(view, file, [comment(1, fields)], true));

  assert.deepEqual(at(plans.view, plans.file, { setting: ['plans', 0, 'price'], side: 'new' }), [[0, [[1, 'found']]]]);
  assert.deepEqual(at(plans.view, plans.file, { setting: ['plans', 1, 'price'], side: 'old' }), [[0, [[1, 'found']]]]);
  assert.deepEqual(at(plans.view, plans.file, { setting: ['plans', 2], side: 'old' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(cells.view, cells.file, { cell: 1, cellId: 'a', side: 'old' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(cells.view, cells.file, { cell: 1, cellId: 'a', side: 'new' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(numbered.view, numbered.file, { cell: 2, side: 'new' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(deckView, BINARY, { slide: 2, side: 'new' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(deckView, BINARY, { slide: 2, side: 'old' }), [[2, [[1, 'found']]]]);
  assert.deepEqual(at(pages, BINARY, { pdfPage: 2, side: 'old' }), [[1, [[1, 'found']]]]);
  assert.deepEqual(at(pages, BINARY, { pdfPage: 2, side: 'new' }), [[2, [[1, 'found']]]]);
});

test('placement: a setting\'s group without lines goes under its last entry', () => {
  const { file, view } = settings({ a: { x: 1, y: 2 }, z: 1 }, { a: { x: 3, y: 4 }, z: 2 });

  assert.deepEqual(under(placeUnitComments(view, file, [comment(1, { setting: ['a'], side: 'new' })], true)), [[1, [[1, 'found']]]]);
});

test('placement: a place not found, or whose quote is gone from its unit, goes to the top as changed since; order is kept', () => {
  const deckView = slides([slide(['Cover', 'Pet insurance made easy'])],
    [slide(['Cover', 'Pet insurance  made\nsimple']), slide(['End'], ['Thank everyone.'])]);
  const pages = pdf([page('Cats from £12 a month.', 1)], [page('Cats from £14 a month.', 2)]);
  const cells = notebook([code('a', 'x')], [code('a', 'total', [stream('12 claims\n')])]);
  const comments = [
    comment(1, { slide: 1, side: 'new', quote: 'insurance made simple' }),
    comment(2, { slide: 1, side: 'new', quote: 'Thank everyone.' }),
    comment(3, { slide: 2, side: 'new', quote: 'Thank everyone.' }),
    comment(4, { slide: 9, side: 'new' }),
    comment(5, { slide: 2, side: 'new', quote: 'End Thank…' }),
    comment(6, { slide: 2, side: 'old' }),
  ];
  const placed = placeUnitComments(deckView, BINARY, comments, false);

  assert.deepEqual(top(placed), [[2, 'changedSince'], [4, 'changedSince'], [6, 'changedSince']]);
  assert.deepEqual(under(placed), [[0, [[1, 'found']]], [1, [[3, 'found'], [5, 'found']]]]);
  assert.deepEqual(under(placeUnitComments(pages, BINARY, [comment(1, { pdfPage: 1, side: 'new', quote: '£14 a month.' })], false)), [[0, [[1, 'found']]]]);
  assert.deepEqual(top(placeUnitComments(pages, BINARY, [comment(1, { pdfPage: 1, side: 'new', quote: '£12' })], false)), [[1, 'changedSince']]);
  assert.deepEqual(under(placeUnitComments(cells.view, cells.file, [comment(1, { cell: 1, cellId: 'a', side: 'new', quote: '12 claims' })], true)), [
    [0, [[1, 'found']]],
  ]);
});

test('placement: a quote from a Markdown cell or output is found in its text as drawn, without the Markdown syntax', () => {
  const markdown = (id, source) => ({ cell_type: 'markdown', id, metadata: {}, source });
  const shown = { output_type: 'display_data', data: { 'text/markdown': 'Sum of **every** claim' }, metadata: {} };
  const cells = [markdown('m', '# Claims\n\nAmounts from `claims.csv`, by *species*.'), code('c', 'total', [shown])];
  const { file, view } = notebook(cells, cells);
  const quoted = (at, quote) => comment(at, { cell: at + 1, cellId: 'mc'[at], side: 'new', quote });

  assert.deepEqual(under(placeUnitComments(view, file, [quoted(0, 'Claims Amounts from claims.csv, by species.')], true)), [[0, [[0, 'found']]]]);
  assert.deepEqual(under(placeUnitComments(view, file, [quoted(1, 'Sum of every claim')], true)), [[1, [[1, 'found']]]]);
});

test('placement: a cell is found by its id after its number changed, and its quote checked on its side', () => {
  const before = notebook([code('a', 'total = 10'), code('b', 'y')], [code('a', 'total = 12'), code('b', 'y')]);
  const fields = unitSelectionFields(before.view, before.file, [run(0, '10', true)], plain).fields;
  const after = notebook([code('n', 'new'), code('a', 'total = 10'), code('b', 'y')], [code('n', 'new'), code('a', 'total = 12'), code('b', 'y')]);
  const { lines, diffLines, ...place } = fields;

  assert.deepEqual([place.cell, place.cellId, place.side, place.quote], [1, 'a', 'old', '10']);
  assert.deepEqual(under(placeUnitComments(after.view, after.file, [comment(1, place)], true)), [[1, [[1, 'found']]]]);
  assert.deepEqual(top(placeUnitComments(after.view, after.file, [comment(1, { ...place, side: 'new' })], true)), [[1, 'changedSince']]);
});

function recordedSettings(subject, path) {
  const file = findPatch(parsePatch(recordedDiff(data, subject, path, { full: true }).diff), path);
  return { file, view: { kind: 'settings', settings: settingsDiff(file, path) } };
}

test('Raise cat prices and add Premium: the cats setting\'s fields, and the added plan\'s position', () => {
  const { file, view } = recordedSettings('Raise cat prices and add Premium', 'site/prices.json');
  const cats = unitFields(view, file, 0).fields;

  assert.deepEqual([cats.setting, cats.side, cats.lines], [['prices', 'cats'], 'new', { side: 'new', start: 4, end: 4 }]);
  assert.deepEqual(cats.diffLines.map((line) => [line.kind, line.text.trim()]), [['-', '"cats": 12,'], ['+', '"cats": 14,']]);
  assert.deepEqual(unitFields(view, file, 2).fields.setting, ['plans', 2]);
  assert.deepEqual(under(placeUnitComments(view, file, [comment(1, cats)], true)), [[0, [[1, 'inPlace']]]]);
});

test('Retitle the site and tidy settings: a replaced list item and its replacement, sharing a row, each go under their own entry', () => {
  const { file, view } = recordedSettings('Retitle the site and tidy settings', 'config/site.yaml');
  const comments = [comment(1, unitFields(view, file, 2).fields), comment(2, unitFields(view, file, 3).fields)];

  assert.deepEqual(under(placeUnitComments(view, file, comments, true)), [[2, [[1, 'inPlace']]], [3, [[2, 'inPlace']]]]);
});

test('Rerun the claims analysis: a cell\'s number, id and lines, an added and a removed cell\'s', () => {
  const path = 'analysis/claims.ipynb';
  const file = findPatch(parsePatch(recordedDiff(data, 'Rerun the claims analysis', path, { full: true }).diff), path);
  const view = { kind: 'notebook', notebook: notebookDiff(file) };
  const [chart, regions, nextSteps] = [unitFields(view, file, 4).fields, unitFields(view, file, 3).fields, unitFields(view, file, 6).fields];

  assert.deepEqual([chart.cell, chart.cellId, chart.side], [5, 'chart', 'new']);
  assert.ok(chart.diffLines.some((line) => line.text.trim() === '"id": "chart",'));
  assert.equal(chart.lines.side, 'new');
  assert.deepEqual([regions.cell, regions.cellId, regions.side], [4, 'regions', 'new']);
  assert.deepEqual([nextSteps.cell, nextSteps.cellId, nextSteps.side, nextSteps.lines.side], [6, 'next-steps', 'old', 'old']);
  assert.deepEqual(under(placeUnitComments(view, file, [comment(1, chart), comment(2, nextSteps)], true)), [[4, [[1, 'inPlace']]], [6, [[2, 'inPlace']]]]);
});

const pitch = (subject) => readPptx(recordedContent(office, subject, 'sales/pitch.pptx'));

test('Refresh the pitch: a changed slide\'s number on each side, and a quote found in it', async () => {
  const view = { kind: 'slides', slides: slidesDiff(await pitch('Start the office files'), await pitch('Refresh the pitch')) };
  const items = unitsOf(view);
  const results = items.findIndex((item) => item.kind === 'changed' && item.old.position === 16);
  const quoted = unitSelectionFields(view, BINARY, [run(1, 'claims paid in '), run(1, 'three'), run(1, 'five', true), run(1, ' days')], plain).fields;

  assert.deepEqual([unitFields(view, BINARY, results).fields, unitFields(view, BINARY, results, 'old').fields], [
    { slide: 15, side: 'new' }, { slide: 16, side: 'old' },
  ]);
  assert.deepEqual(quoted, { slide: 2, side: 'new', quote: 'claims paid in three days' });
  assert.deepEqual(under(placeUnitComments(view, BINARY, [comment(1, quoted)], false)), [[1, [[1, 'found']]]]);
});

test('Update the brochure prices: a changed page\'s number, and a quote from its text', () => {
  const { commits } = parseLog(recorded(office, 'log', { scope: 'all' }));
  const commit = commits.find((candidate) => candidate.subject === 'Update the brochure prices');
  const read = (hash) => readPdf(recorded(office, 'pdf', { hash, path: 'marketing/brochure.pdf' })).pages;
  const view = { kind: 'pdf', pdf: pdfDiff(read(commit.parents[0]), read(commit.hash)) };
  const prices = unitsOf(view).findIndex((item) => item.kind === 'changed' && item.old === 3);
  const quoted = unitSelectionFields(view, BINARY, [run(prices, 'Cats from £'), run(prices, '14'), run(prices, ' a month.')], plain).fields;

  assert.deepEqual([unitFields(view, BINARY, prices).fields, unitFields(view, BINARY, prices, 'old').fields], [
    { pdfPage: 5, side: 'new' }, { pdfPage: 4, side: 'old' },
  ]);
  assert.deepEqual(quoted, { pdfPage: 5, side: 'new', quote: 'Cats from £14 a month.' });
  assert.deepEqual(under(placeUnitComments(view, BINARY, [comment(1, quoted)], false)), [[prices, [[1, 'found']]]]);
});

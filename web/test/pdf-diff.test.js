import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseLog } from '../js/parse.js';
import { countsText, drawingWidth, foldPages, pdfDiff, readPdf } from '../js/pdf-diff.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const office = loadFixtures('office');

const fingerprint = (seed) => seed.toString(16).padStart(64, '0');
const page = (text, seed = 1, { width = 612, height = 792 } = {}) => ({ width, height, text, fingerprint: fingerprint(seed) });
const label = (item) => {
  if (item.kind === 'fold') return `fold ${item.items.length}`;
  if (item.kind === 'removed' || item.kind === 'added') return `${item.kind} ${item.index}`;
  return `${item.kind} ${item.old} → ${item.new}`;
};
const labels = (oldPages, newPages) => pdfDiff(oldPages, newPages).items.map(label);
const segmentsOf = (item) => item.segments.map((segment) => [segment.op, segment.text]);

test('readPdf reads each state, ignoring working', () => {
  const pages = [page('Cover', 7)];

  assert.deepEqual(readPdf({ state: 'pages', pages, working: '1246\n' }), { state: 'pages', pages });
  for (const state of ['absent', 'notRegular', 'unreadable', 'locked']) assert.deepEqual(readPdf({ state, working: '' }), { state });
  assert.deepEqual(readPdf({ state: 'tooLarge', size: 12_000_000 }), { state: 'tooLarge', size: 12_000_000 });
  assert.deepEqual(readPdf({ state: 'tooManyPages', count: 501 }), { state: 'tooManyPages', count: 501 });
});

test('readPdf throws naming what was expected for each malformed field', () => {
  const pages = (fields) => ({ state: 'pages', pages: [{ ...page('Cover'), ...fields }] });
  const cases = [
    [null, /expected an object/],
    [{ state: 'drawn' }, /expected a state of pages/],
    [{ state: 'pages', pages: {} }, /expected pages to be a list/],
    [{ state: 'pages', pages: ['Cover'] }, /expected page 0 to be an object/],
    [pages({ width: 0 }), /expected page 0's width to be a positive number/],
    [pages({ height: Infinity }), /expected page 0's height to be a positive number/],
    [pages({ width: '612' }), /expected page 0's width to be a positive number/],
    [pages({ text: null }), /expected page 0's text to be a string/],
    [pages({ fingerprint: 'ABC' }), /expected page 0's fingerprint to be 64 lowercase hex digits/],
    [pages({ fingerprint: fingerprint(1).toUpperCase().replace(/^0/, 'F') }), /fingerprint to be 64 lowercase hex digits/],
    [{ state: 'tooLarge', size: -1 }, /expected size to be a whole number from 0/],
    [{ state: 'tooManyPages' }, /expected count to be a whole number from 1/],
  ];

  for (const [reply, message] of cases) assert.throws(() => readPdf(reply), message, JSON.stringify(reply));
});

test('pages with equal fingerprints, sizes and texts are unchanged, and the shortest edit script keeps them', () => {
  const result = labels([page('One', 1), page('Two', 2), page('Three', 3)], [page('One', 1), page('Three', 3)]);

  assert.deepEqual(result, ['unchanged 0 → 0', 'removed 1', 'unchanged 2 → 1']);
});

test('a page whose size alone changed is changed', () => {
  assert.deepEqual(labels([page('One', 1)], [page('One', 1, { width: 792, height: 612 })]), ['changed 0 → 0']);
});

test('between kept pages, removed and added pages pair when their texts are alike, else are removed, then added', () => {
  const result = labels(
    [page('Cover', 1), page('Apples are red.', 2), page('The cats were small.', 3), page('End', 4)],
    [page('Cover', 1), page('Quantum fields vary.', 5), page('The cats were tiny.', 6), page('End', 4)],
  );

  assert.deepEqual(result, ['unchanged 0 → 0', 'changed 2 → 2', 'removed 1', 'added 1', 'unchanged 3 → 3']);
});

test('pages without text pair with each other', () => {
  assert.deepEqual(labels([page('', 1), page('End', 9)], [page(' \n', 2), page('End', 9)]), ['changed 0 → 0', 'unchanged 1 → 1']);
});

test('a page whose look alone changed has no segments', () => {
  const [item] = pdfDiff([page('Paws & Claws', 1)], [page('Paws &   Claws', 2)]).items;

  assert.deepEqual([item.kind, item.segments], ['changed', null]);
});

test('a page whose text changed has its word segments, whitespace runs as one space', () => {
  const [item] = pdfDiff([page('Prices\nCats from £12 a month.', 1)], [page('Prices\n\nCats from £14  a month.', 2)]).items;

  assert.deepEqual(segmentsOf(item), [['equal', 'Prices Cats from £'], ['delete', '12'], ['insert', '14'], ['equal', ' a month.']]);
});

test('a page whose text is over 20,000 characters has no segments', () => {
  const long = 'word '.repeat(4_000);
  const [item] = pdfDiff([page(`${long}one`, 1)], [page(`${long}two`, 2)]).items;

  assert.deepEqual([item.kind, item.segments], ['changed', null]);
});

test('a PDF whose pages are all unchanged changed only its data', () => {
  const pages = [page('One', 1), page('Two', 2)];

  assert.equal(pdfDiff(pages, pages).dataOnly, true);
  assert.equal(pdfDiff(pages, [page('One', 1), page('Two', 3)]).dataOnly, false);
  assert.equal(pdfDiff(null, pages).dataOnly, false);
});

test('foldPages folds every run of unchanged pages, one page long included, keeping open a page showing a kept row', () => {
  const oldPages = [1, 2, 3, 4, 5, 6].map((seed) => page(`Page ${seed}`, seed));
  const newPages = [page('Page 1', 1), page('Page 2 edited', 20), page('Page 3', 3), page('Page 4', 4), page('Page 5', 5), page('Page 6', 6)];
  const { items } = pdfDiff(oldPages, newPages);

  assert.deepEqual(foldPages(items).map(label), ['fold 1', 'changed 1 → 1', 'fold 4']);
  assert.deepEqual(foldPages(items, [3]).map(label), ['fold 1', 'changed 1 → 1', 'fold 1', 'unchanged 3 → 3', 'fold 2']);
});

test('an added file\'s pages are added and a deleted file\'s removed, unfolded', () => {
  const pages = [page('One', 1), page('Two', 2)];
  const added = pdfDiff(null, pages);
  const removed = pdfDiff(pages, null);

  assert.deepEqual([added.status, foldPages(added.items).map(label)], ['added', ['added 0', 'added 1']]);
  assert.deepEqual([removed.status, foldPages(removed.items).map(label)], ['removed', ['removed 0', 'removed 1']]);
});

test('counts count changed, added and removed pages, and countsText names pages once in both vocabularies', () => {
  const { counts } = pdfDiff([page('A', 1), page('Bee b', 2), page('Gone away', 3)], [page('A', 1), page('Bee c', 4), page('New one', 5)]);

  assert.deepEqual(counts, { pagesChanged: 1, pagesAdded: 1, pagesRemoved: 1 });
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(countsText({ pagesChanged: 2, pagesAdded: 1, pagesRemoved: 0 }, words), '2 pages changed, 1 added');
    assert.equal(countsText({ pagesChanged: 1, pagesAdded: 0, pagesRemoved: 3 }, words), '1 page changed, 3 removed');
    assert.equal(countsText({ pagesChanged: 0, pagesAdded: 1, pagesRemoved: 1 }, words), '1 page added, 1 removed');
    assert.equal(countsText({ pagesChanged: 0, pagesAdded: 0, pagesRemoved: 0 }, words), '');
  }
});

test('drawingWidth multiplies by the scale and rounds up to a multiple of 200, from 200 to 2400', () => {
  assert.deepEqual([drawingWidth(600, 1), drawingWidth(600, 2), drawingWidth(601, 1), drawingWidth(450.5, 2)], [600, 1200, 800, 1000]);
  assert.deepEqual([drawingWidth(0, 2), drawingWidth(40, 1), drawingWidth(1300, 2), drawingWidth(2400, 1)], [200, 200, 2400, 2400]);
});

const { commits } = parseLog(recorded(office, 'log', { scope: 'all' }));
function pagesOf(subject, path) {
  const commit = commits.find((candidate) => candidate.subject === subject);
  const read = (hash) => readPdf(recorded(office, 'pdf', { hash, path }));
  return [read(commit.parents[0]).pages, read(commit.hash).pages];
}
const recordedDiff = (subject, path) => pdfDiff(...pagesOf(subject, path));

test('Update the brochure prices: the cover changed without segments, page 2 added, old page 4 changed as 5 with the price, folds and counts', () => {
  const result = recordedDiff('Update the brochure prices', 'marketing/brochure.pdf');
  const [cover, prices] = result.items.filter((item) => item.kind === 'changed');

  assert.deepEqual(foldPages(result.items).map(label), ['changed 0 → 0', 'added 1', 'fold 2', 'changed 3 → 4', 'fold 2']);
  assert.equal(cover.segments, null);
  assert.deepEqual(segmentsOf(prices), [
    ['equal', 'Prices Dogs from £18 a month. Cats from £'], ['delete', '12'], ['insert', '14'], ['equal', ' a month. Rabbits from £7.50 a month.'],
  ]);
  assert.deepEqual(result.counts, { pagesChanged: 2, pagesAdded: 1, pagesRemoved: 0 });
});

test('Re-export the brochure: only the data changed', () => {
  assert.equal(recordedDiff('Re-export the brochure', 'marketing/brochure.pdf').dataOnly, true);
});

test('Fix the claim form\'s address: page 2 changed', () => {
  const { items } = recordedDiff('Fix the claim form\'s address', 'claims/claim-form.pdf');

  assert.deepEqual(items.map(label), ['unchanged 0 → 0', 'changed 1 → 1']);
});

test('the untracked flyer is added', () => {
  const { state, pages } = readPdf(recorded(office, 'pdf', { path: 'marketing/flyer.pdf' }));
  const result = pdfDiff(null, pages);

  assert.deepEqual([state, result.status, result.items.map(label)], ['pages', 'added', ['added 0']]);
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { changesSummary } from '../js/changes-summary.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const change = (path, status = 'M', oldPath = null) => ({ status, path, oldPath, added: 1, deleted: 1 });
const summary = (changes) => changesSummary(changes, WORDS.gitTerms);

function commitChanges(name, subject) {
  const fixtures = loadFixtures(name);
  const { commits } = parseLog(recorded(fixtures, 'log', { scope: 'all' }));
  const commit = commits.find((candidate) => candidate.subject === subject);
  return parseChanges(recorded(fixtures, 'changes', { hash: commit.hash, parent: commit.parents[0] ?? 'empty' }));
}

test('an empty list has no summary', () => {
  assert.equal(summary([]), '');
});

test('documents name one, two, or the first and a count of the others', () => {
  assert.deepEqual(
    [
      summary([change('chapters/02-harbour.md')]),
      summary([change('chapters/02-harbour.md'), change('notes.txt')]),
      summary([change('chapters/02-harbour.md'), change('chapters/03-storm.markdown'), change('notes.txt')]),
      summary([change('a.md'), change('b.md'), change('c.text'), change('d.md')]),
    ],
    ['02-harbour changed', '02-harbour and notes changed', '02-harbour and 2 other documents changed', 'a and 3 other documents changed'],
  );
});

test('the documents named are the first in the files pane\'s order, folders first', () => {
  assert.equal(summary([change('notes.txt'), change('b.md'), change('chapters/a.md')]), 'a and 2 other documents changed');
  assert.equal(summary([change('notes.txt'), change('chapters/a.md')]), 'a and notes changed');
});

test('images, SVGs among them, name one and count two or more', () => {
  assert.deepEqual(
    [
      summary([change('images/map.svg', 'A')]),
      summary([change('images/map.svg'), change('images/cover.png')]),
      summary([change('a.png'), change('b.jpg'), change('c.svg')]),
    ],
    ['map added', '2 images changed', '3 images changed'],
  );
});

test('other files name one and count two or more as other files after other groups, or as files alone', () => {
  assert.deepEqual(
    [
      summary([change('build.js')]),
      summary([change('build.js'), change('fonts/serif.woff2')]),
      summary([change('build.js'), change('a.css'), change('b.css')]),
      summary([change('notes.txt'), change('build.js'), change('fonts/serif.woff2')]),
      summary([change('cover.png'), change('build.js'), change('a.css'), change('b.css')]),
    ],
    ['build.js changed', '2 files changed', '3 files changed', 'notes changed and 2 other files changed', 'cover replaced and 3 other files changed'],
  );
});

test('a document\'s or an image\'s name drops only its last extension, and another file keeps its whole name', () => {
  assert.equal(summary([change('docs/v1.2.notes.md'), change('photos/a.b.png'), change('Makefile')]), 'v1.2.notes changed, a.b replaced and Makefile changed');
});

test('a group of additions is added, of deletions removed, and of anything else changed', () => {
  assert.deepEqual(
    [
      summary([change('a.md', 'A'), change('b.txt', 'A')]),
      summary([change('a.md', 'D'), change('b.txt', 'D')]),
      summary([change('a.md', 'A'), change('b.txt', 'D')]),
      summary([change('a.png', 'D'), change('b.png', 'D')]),
      summary([change('a.js', 'A'), change('b.js', 'M')]),
    ],
    ['a and b added', 'a and b removed', 'a and b changed', '2 images removed', '2 files changed'],
  );
});

test('a lone modified image is replaced, and two are changed', () => {
  assert.deepEqual(
    [summary([change('images/cover.png')]), summary([change('images/map.svg')]), summary([change('a.png'), change('b.png')])],
    ['cover replaced', 'map replaced', '2 images changed'],
  );
});

test('a rename, a copy and a type change are changed, even of a lone image', () => {
  assert.deepEqual(
    [
      summary([change('chapters/02-harbour.md', 'R', 'chapters/02-port.md')]),
      summary([change('images/cover.png', 'R', 'cover.png')]),
      summary([change('copy.md', 'C', 'a.md')]),
      summary([change('link.png', 'T')]),
    ],
    ['02-harbour changed', 'cover changed', 'copy changed', 'link changed'],
  );
});

test('phrases join with commas, the last one with "and"', () => {
  assert.deepEqual(
    [
      summary([change('a.md')]),
      summary([change('a.md'), change('b.png', 'A')]),
      summary([change('a.md'), change('b.png', 'A'), change('c.js', 'D')]),
    ],
    ['a changed', 'a changed and b added', 'a changed, b added and c.js removed'],
  );
});

test('groups go documents, images, then other files, whatever the files\' order', () => {
  assert.equal(summary([change('c.js'), change('b.png'), change('a.md')]), 'a changed, b replaced and c.js changed');
});

test('tables, workbooks among them, notebooks and settings files each name one, two, or the first and a count of the others', () => {
  assert.deepEqual(
    [
      summary([change('data/claims.csv')]),
      summary([change('data/claims.csv'), change('reports/budget.xlsx')]),
      summary([change('a.csv'), change('b.tsv'), change('c.tab'), change('d.xlsm')]),
      summary([change('analysis/claims.ipynb', 'A')]),
      summary([change('a.ipynb', 'A'), change('b.ipynb', 'A')]),
      summary([change('a.ipynb', 'A'), change('b.ipynb', 'A'), change('c.ipynb', 'A')]),
      summary([change('site/prices.json', 'D')]),
      summary([change('.vscode/settings.jsonc'), change('config/site.yaml')]),
      summary([change('a.json'), change('b.jsonc'), change('c.yaml'), change('d.yml')]),
    ],
    [
      'claims changed',
      'claims and budget changed',
      'a and 3 other tables changed',
      'claims added',
      'a and b added',
      'a and 2 other notebooks added',
      'prices removed',
      'settings and site changed',
      'a and 3 other settings files changed',
    ],
  );
});

test('groups go documents, tables, notebooks, settings files, images, then other files', () => {
  assert.equal(
    summary([change('f.js'), change('e.png'), change('d.yaml'), change('c.ipynb'), change('b.xlsx'), change('a.md')]),
    'a changed, b changed, c changed, d changed, e replaced and f.js changed',
  );
});

test('Word documents and PDFs are named among documents', () => {
  assert.deepEqual(
    [
      summary([change('policy/wording.docx')]),
      summary([change('policy/wording.docx'), change('marketing/brochure.pdf')]),
      summary([change('notes.md'), change('policy/wording.docm', 'A'), change('a.PDF', 'A')]),
    ],
    ['wording changed', 'brochure and wording changed', 'wording and 2 other documents changed'],
  );
});

test('presentations name one, two, or the first and a count of the others', () => {
  assert.deepEqual(
    [
      summary([change('sales/pitch.pptx')]),
      summary([change('sales/pitch.pptx', 'A'), change('sales/review.pptm', 'A')]),
      summary([change('a.pptx', 'D'), change('b.pptx', 'D'), change('c.pptm', 'D')]),
    ],
    ['pitch changed', 'pitch and review added', 'a and 2 other presentations removed'],
  );
});

test('presentations follow documents and come before the other groups', () => {
  assert.deepEqual(
    [
      summary([change('sales/pitch.pptx'), change('policy/wording.docx'), change('marketing/brochure.pdf')]),
      summary([change('a.pptx'), change('b.pptx', 'A'), change('c.pptx'), change('wording.docx', 'A')]),
      summary([change('f.js'), change('e.png'), change('d.yaml'), change('c.ipynb'), change('b.xlsx'), change('p.pptx'), change('a.pdf')]),
    ],
    [
      'brochure and wording changed and pitch changed',
      'wording added and a and 2 other presentations changed',
      'a changed, p changed, b changed, c changed, d changed, e replaced and f.js changed',
    ],
  );
});

test('unlisted changes count as other files after the named groups', () => {
  assert.equal(
    changesSummary([change('data/claims.csv'), change('site/prices.json')], WORDS.gitTerms, 2),
    'claims changed, prices changed and 2 other files changed',
  );
});

test('the book set\'s Start the book summarizes its two documents, three images and two other files', () => {
  assert.equal(summary(commitChanges('book', 'Start the book')), '01-arrival and notes added, 3 images added and 2 other files added');
});

test('the data set\'s Start the data folder summarizes its two tables, one notebook and three settings files', () => {
  assert.equal(summary(commitChanges('data', 'Start the data folder')), 'claims and budget added, claims added and settings and 2 other settings files added');
});

test('the office set\'s Start the office files summarizes its two documents and one presentation', () => {
  assert.equal(summary(commitChanges('office', 'Start the office files')), 'brochure and wording added and pitch added');
});

test('the office set\'s claim form and old files are three documents', () => {
  assert.equal(summary(commitChanges('office', 'Add the claim form and old files')), 'claim-form and 2 other documents added');
});

test('both vocabularies give the same summary', () => {
  const data = ['a.csv', 'b.xlsx', 'c.csv', 'd.ipynb', 'e.ipynb', 'f.ipynb', 'g.json', 'h.yml', 'i.yaml'].map((path) => change(path));
  const office = ['a.docx', 'b.pdf', 'c.pptx', 'd.pptx', 'e.pptm'].map((path) => change(path));
  const book = commitChanges('book', 'Start the book');
  const recordedSets = [book, commitChanges('data', 'Start the data folder'), commitChanges('office', 'Start the office files')];
  for (const changes of [...recordedSets, data, office, [change('a.md'), change('b.png'), change('c.js'), change('d.js')], []]) {
    assert.equal(changesSummary(changes, WORDS.plainWords), changesSummary(changes, WORDS.gitTerms));
  }
});

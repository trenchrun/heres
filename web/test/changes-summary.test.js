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
      summary([change('build.sh')]),
      summary([change('build.sh'), change('fonts/serif.woff2')]),
      summary([change('build.sh'), change('a.css'), change('b.css')]),
      summary([change('notes.txt'), change('build.sh'), change('fonts/serif.woff2')]),
      summary([change('cover.png'), change('build.sh'), change('a.css'), change('b.css')]),
    ],
    ['build.sh changed', '2 files changed', '3 files changed', 'notes changed and 2 other files changed', 'cover replaced and 3 other files changed'],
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
      summary([change('a.sh', 'A'), change('b.sh', 'M')]),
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
      summary([change('a.md'), change('b.png', 'A'), change('c.sh', 'D')]),
    ],
    ['a changed', 'a changed and b added', 'a changed, b added and c.sh removed'],
  );
});

test('groups go documents, images, then other files, whatever the files\' order', () => {
  assert.equal(summary([change('c.sh'), change('b.png'), change('a.md')]), 'a changed, b replaced and c.sh changed');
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
    summary([change('f.sh'), change('e.png'), change('d.yaml'), change('c.ipynb'), change('b.xlsx'), change('a.md')]),
    'a changed, b changed, c changed, d changed, e replaced and f.sh changed',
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
      summary([change('f.sh'), change('e.png'), change('d.yaml'), change('c.ipynb'), change('b.xlsx'), change('p.pptx'), change('a.pdf')]),
    ],
    [
      'brochure and wording changed and pitch changed',
      'wording added and a and 2 other presentations changed',
      'a changed, p changed, b changed, c changed, d changed, e replaced and f.sh changed',
    ],
  );
});

test('translation files name one, two, or the first and a count of the others, by their whole names', () => {
  assert.deepEqual(
    [
      summary([change('ios/en.lproj/Localizable.strings')]),
      summary([change('ios/Localizable.xcstrings', 'A'), change('res/values-de/strings.xml', 'A')]),
      summary([change('a.strings'), change('b.xcstrings'), change('res/values/strings.xml'), change('res/values-fr-rCA/strings.xml')]),
    ],
    ['Localizable.strings changed', 'Localizable.xcstrings and strings.xml added', 'strings.xml and 3 other translation files changed'],
  );
});

test('code files name one by its whole name and count two or more', () => {
  assert.deepEqual(
    [
      summary([change('web/src/Pricing.tsx')]),
      summary([change('a.py', 'A'), change('b.swift', 'A')]),
      summary([change('a.js'), change('b.ts'), change('c.kt', 'D')]),
    ],
    ['Pricing.tsx changed', '2 code files added', '3 code files changed'],
  );
});

test('RTF, old Word, OpenDocument and Pages files are named among documents, their decks among presentations and their sheets among tables', () => {
  assert.deepEqual(
    [
      summary([change('launch/brief.rtf'), change('notes.md')]),
      summary([change('a.pages', 'A'), change('b.odt', 'A'), change('c.doc', 'A')]),
      summary([change('sales/pitch.key'), change('sales/review.pptx')]),
      summary([change('a.numbers'), change('b.csv'), change('c.xls')]),
    ],
    ['brief and notes changed', 'a and 2 other documents added', 'pitch and review changed', 'a and 2 other tables changed'],
  );
});

test('artwork counts among images, replaced when one is modified alone', () => {
  assert.deepEqual(
    [summary([change('art/badge.psd')]), summary([change('art/badge.psd', 'A')]), summary([change('art/badge.psd'), change('images/cover.png')])],
    ['badge replaced', 'badge added', '2 images changed'],
  );
});

test('videos and sounds each name one without its extension and count two or more', () => {
  assert.deepEqual(
    [
      summary([change('ads/spring.mp4')]),
      summary([change('ads/spring.mp4', 'A'), change('ads/summer.mov', 'A')]),
      summary([change('a.mp4', 'A'), change('b.mov'), change('c.m4v', 'D')]),
      summary([change('sound/jingle.wav')]),
      summary([change('a.mp3', 'D'), change('b.flac', 'D')]),
      summary([change('a.mp3', 'A'), change('b.flac'), change('c.wav')]),
    ],
    ['spring changed', '2 videos added', '3 videos changed', 'jingle changed', '2 sounds removed', '3 sounds changed'],
  );
});

test('3D models and fonts are other files, named with their extensions', () => {
  assert.deepEqual(
    [
      summary([change('print/tag.stl', 'D')]),
      summary([change('print/tag.stl'), change('fonts/serif.ttf')]),
      summary([change('notes.txt'), change('print/tag.stl'), change('build.sh')]),
    ],
    ['tag.stl removed', '2 files changed', 'notes changed and 2 other files changed'],
  );
});

test('videos follow images, then sounds, before code files and other files', () => {
  assert.equal(
    summary([change('e.stl'), change('d.js'), change('c.wav'), change('b.mp4'), change('a.psd')]),
    'a replaced, b changed, c changed, d.js changed and e.stl changed',
  );
});

test('groups go documents, presentations, tables, notebooks, settings files, translation files, images, code files, then other files', () => {
  assert.equal(
    summary([
      change('i.sh'), change('h.js'), change('g.png'), change('f.strings'), change('e.yaml'), change('d.ipynb'), change('c.xlsx'), change('b.pptx'),
      change('a.md'),
    ]),
    'a changed, b changed, c changed, d changed, e changed, f.strings changed, g replaced, h.js changed and i.sh changed',
  );
});

test('unlisted changes count as other files after the named groups', () => {
  assert.equal(
    changesSummary([change('data/claims.csv'), change('site/prices.json')], WORDS.gitTerms, 2),
    'claims changed, prices changed and 2 other files changed',
  );
});

test('the book set\'s Start the book summarizes its two documents, three images, one code file and one other file', () => {
  assert.equal(summary(commitChanges('book', 'Start the book')), '01-arrival and notes added, 3 images added, build.js added and serif.woff2 added');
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

test('the app set\'s Friendlier renewal reminder changes four code files', () => {
  assert.equal(summary(commitChanges('app', 'Friendlier renewal reminder')), '4 code files changed');
});

test('the app set\'s Add German translations changes three translation files, the catalog among them', () => {
  assert.equal(summary(commitChanges('app', 'Add German translations')), 'strings.xml and 2 other translation files changed');
});

test('the app set\'s Rename the quote button changes translation files, then the pricing page\'s code', () => {
  assert.equal(summary(commitChanges('app', 'Rename the quote button')), 'strings.xml and 3 other translation files changed and Pricing.tsx changed');
});

test('the app set\'s Refactor the price calculation changes two code files', () => {
  assert.equal(summary(commitChanges('app', 'Refactor the price calculation')), '2 code files changed');
});

test('the media set\'s Add the launch material summarizes its two documents, two pieces of artwork, one sound and one 3D model', () => {
  assert.equal(summary(commitChanges('media', 'Add the launch material')), 'brief and terms added, 2 images added, jingle added and tag.stl added');
});

test('both vocabularies give the same summary', () => {
  const data = ['a.csv', 'b.xlsx', 'c.csv', 'd.ipynb', 'e.ipynb', 'f.ipynb', 'g.json', 'h.yml', 'i.yaml'].map((path) => change(path));
  const office = ['a.docx', 'b.pdf', 'c.pptx', 'd.pptx', 'e.pptm'].map((path) => change(path));
  const book = commitChanges('book', 'Start the book');
  const recordedSets = [book, commitChanges('data', 'Start the data folder'), commitChanges('office', 'Start the office files')];
  const app = [commitChanges('app', 'Rename the quote button'), commitChanges('app', 'Friendlier renewal reminder')];
  const code = ['a.strings', 'b.xcstrings', 'c.strings', 'd.swift', 'e.kt'].map((path) => change(path));
  const media = ['a.mp4', 'b.mov', 'c.wav', 'd.mp3', 'e.caf', 'f.psd'].map((path) => change(path));
  for (const changes of [...recordedSets, ...app, data, office, code, media, [change('a.md'), change('b.png'), change('c.sh'), change('d.sh')], []]) {
    assert.equal(changesSummary(changes, WORDS.plainWords), changesSummary(changes, WORDS.gitTerms));
  }
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { estimatedHeight, reloadPlan, reportedKey, sectionKey, sections, toLoad, windowKeys } from '../js/changes-scroll.js';
import { parseChanges, parseLog } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

function commitChanges(name, subject) {
  const fixtures = loadFixtures(name);
  const { commits } = parseLog(recorded(fixtures, 'log', { scope: 'all' }));
  const commit = commits.find((candidate) => candidate.subject === subject);
  return parseChanges(recorded(fixtures, 'changes', { hash: commit.hash, parent: commit.parents[0] ?? 'empty' }));
}

const paths = ({ sections: list }) => list.map(({ change }) => (change.oldPath === null ? change.path : `${change.oldPath} → ${change.path}`));
const change = (path, fields = {}) => ({ status: 'M', path, oldPath: null, added: 1, deleted: 1, ...fields });
const section = (path, fields) => ({ key: JSON.stringify([path, null]), change: change(path, fields) });
const box = (path, top, bottom) => ({ key: JSON.stringify([path, null]), top, bottom });
const keys = (...names) => names.map((name) => JSON.stringify([name, null]));
const none = { loaded: new Set(), loading: new Set() };
const SCREEN = 600;

test('the book set\'s Start the book shows its sections in the files pane\'s order: folders first, then files, each by name', () => {
  assert.deepEqual(paths(sections(commitChanges('book', 'Start the book'))), [
    'chapters/01-arrival.md',
    'fonts/serif.woff2',
    'images/cover.png',
    'images/map.svg',
    'images/sketch.jpg',
    'build.js',
    'notes.txt',
  ]);
});

test('the scripted set\'s initial commit orders a dotfile before the other files, after the folders', () => {
  assert.deepEqual(paths(sections(commitChanges('scripted', 'Initial commit'))), [
    'assets/logo.png',
    'src/app/main.txt',
    'src/util.txt',
    '.gitattributes',
    'README.md',
  ]);
});

test('a copy and its source are two sections, each keyed by its path and old path', () => {
  const list = sections(commitChanges('scripted', 'Merge feature/a')).sections;

  assert.deepEqual(list.map(({ key }) => key), [
    JSON.stringify(['docs/a.md', null]),
    JSON.stringify(['src/app/copy.txt', 'src/app/main.txt']),
    JSON.stringify(['src/app/main.txt', null]),
  ]);
});

test('no changes have no sections', () => {
  assert.deepEqual(sections([]), { sections: [], more: 0 });
});

test('more than 300 changes show the first 300 sections and count the rest', () => {
  const changes = Array.from({ length: 302 }, (_, at) => change(`f${String(at).padStart(3, '0')}.md`));

  const { sections: shown, more } = sections(changes);

  assert.deepEqual([shown.length, shown.at(-1).change.path, more], [300, 'f299.md', 2]);
});

test('exactly 300 changes show every section', () => {
  const changes = Array.from({ length: 300 }, (_, at) => change(`f${at}.md`));

  assert.equal(sections(changes).more, 0);
});

test('showAll shows every section past the cap', () => {
  const changes = Array.from({ length: 302 }, (_, at) => change(`f${at}.md`));

  assert.deepEqual([sections(changes, { showAll: true }).sections.length, sections(changes, { showAll: true }).more], [302, 0]);
});

test('toLoad loads the visible sections and those within one screen above and below, nearest first, but not further', () => {
  const boxes = [box('far-above', 0, 100), box('above', 300, 450), box('visible', 1000, 1300), box('below', 1700, 2000), box('far-below', 2300, 2500)];

  assert.deepEqual(toLoad(boxes, { top: 1000, height: 600 }, none), keys('visible', 'below', 'above'));
});

test('windowKeys holds every section within one screen of the visible area, loaded or not', () => {
  const boxes = [box('far-above', 0, 100), box('above', 300, 450), box('visible', 1000, 1300), box('below', 1700, 2000), box('far-below', 2300, 2500)];

  assert.deepEqual(windowKeys(boxes, { top: 1000, height: 600 }), new Set(keys('above', 'visible', 'below')));
});

test('toLoad leaves a section ending exactly a screen above the visible area', () => {
  assert.deepEqual(toLoad([box('edge', 0, 400)], { top: 1000, height: 600 }, none), []);
});

test('toLoad orders sections by their distance from the visible area, nearest first', () => {
  const boxes = [box('a', 0, 100), box('b', 300, 900), box('c', 1720, 1800), box('d', 1710, 1760), box('e', 1000, 1100)];

  assert.deepEqual(toLoad(boxes, { top: 1000, height: 600 }, none), keys('e', 'b', 'd', 'c'));
});

test('toLoad skips loaded and loading sections, and loads at most four at once', () => {
  const boxes = ['a', 'b', 'c', 'd', 'e', 'f', 'g'].map((name, at) => box(name, at * 100, at * 100 + 100));

  const next = toLoad(boxes, { top: 0, height: 600 }, { loaded: new Set(keys('a')), loading: new Set(keys('b', 'c')) });

  assert.deepEqual(next, keys('d', 'e'));
});

test('toLoad loads nothing while four sections load', () => {
  assert.deepEqual(toLoad([box('a', 0, 100)], { top: 0, height: 600 }, { loaded: new Set(), loading: new Set(keys('w', 'x', 'y', 'z')) }), []);
});

test('toLoad loads nothing in a scroll without height', () => {
  assert.deepEqual(toLoad([box('a', 0, 100)], { top: 0, height: 0 }, none), []);
});

test('estimatedHeight grows with a line diff\'s changed lines', () => {
  assert.ok(estimatedHeight(change('a.js', { added: 10, deleted: 0 }), 'lines', SCREEN) > estimatedHeight(change('a.js'), 'lines', SCREEN));
});

for (const view of ['table', 'settings', 'notebook']) {
  test(`estimatedHeight of a ${view} view grows with its changed lines`, () => {
    assert.ok(estimatedHeight(change('f', { added: 10, deleted: 2 }), view, SCREEN) > estimatedHeight(change('f'), view, SCREEN));
  });
}

test('estimatedHeight of a table is a grid row per changed line and the counts line, above the least height', () => {
  const height = (added) => estimatedHeight(change('f.csv', { added, deleted: 0 }), 'table', SCREEN);

  assert.ok(height(1) > 60);
  assert.equal(height(3) - height(2), height(2) - height(1));
});

test('a table\'s grid row is shorter than a document\'s line, and a settings entry no taller than a grid row', () => {
  const at = (view, added) => estimatedHeight(change('f', { added, deleted: 0 }), view, 10_000);
  const height = (view) => at(view, 8) - at(view, 4);

  assert.ok(height('table') < height('prose'));
  assert.ok(height('settings') <= height('table'));
  assert.equal(height('notebook'), height('prose'));
});

for (const [name, fields, view] of [
  ['a line diff', { added: 5000, deleted: 5000 }, 'lines'],
  ['a document', { added: 400, deleted: 0 }, 'prose'],
  ['a table', { added: 400, deleted: 0 }, 'table'],
  ['a settings file', { added: 400, deleted: 0 }, 'settings'],
  ['a notebook', { added: 400, deleted: 0 }, 'notebook'],
  ['an untracked file without counts', { added: null, deleted: null, untracked: true }, 'lines'],
]) {
  test(`estimatedHeight of ${name} is at most one screen`, () => {
    assert.equal(estimatedHeight(change('f', fields), view, SCREEN), SCREEN);
  });
}

for (const [name, fields, view] of [
  ['an unchanged rename', { status: 'R', added: 0, deleted: 0 }, 'lines'],
  ['a binary file', { added: null, deleted: null }, 'lines'],
  ['an image', { added: null, deleted: null }, 'image'],
  ['a one-line document', { added: 1, deleted: 0 }, 'prose'],
  ['a workbook', { added: null, deleted: null }, 'table'],
]) {
  test(`estimatedHeight of ${name} is a body between the least height and a screen`, () => {
    const height = estimatedHeight(change('f', fields), view, SCREEN);

    assert.ok(height >= 60 && height < SCREEN, `got ${height}`);
  });
}

for (const [name, fields] of [
  ['without line counts', { added: null, deleted: null }],
  ['with line counts', { added: 3, deleted: 1 }],
]) {
  test(`estimatedHeight of a document view ${name} is a screen`, () => {
    assert.equal(estimatedHeight(change('policy/wording.docx', fields), 'document', SCREEN), SCREEN);
  });
}

test('estimatedHeight never exceeds a screen smaller than the least height', () => {
  assert.equal(estimatedHeight(change('f'), 'lines', 40), 40);
});

test('reloadPlan reloads a loaded section in the window and marks one outside it stale', () => {
  const before = [section('in.md'), section('out.md'), section('idle.md')];

  const plan = reloadPlan({ sections: before, loaded: new Set(keys('in.md', 'out.md')) }, before, new Set(keys('in.md', 'idle.md')));

  assert.deepEqual(plan, { reload: keys('in.md'), stale: keys('out.md'), removed: [], added: [] });
});

test('reloadPlan reloads a changed file\'s loaded section, which keeps its key', () => {
  const before = [section('a.md', { added: 1 })];
  const after = [section('a.md', { added: 3 })];

  assert.deepEqual(reloadPlan({ sections: before, loaded: new Set(keys('a.md')) }, after, new Set(keys('a.md'))).reload, keys('a.md'));
});

test('reloadPlan removes the sections of files no longer changed, loaded or not', () => {
  const before = [section('gone.md'), section('kept.md'), section('idle.md')];

  const plan = reloadPlan({ sections: before, loaded: new Set(keys('gone.md', 'kept.md')) }, [section('kept.md')], new Set(keys('gone.md', 'kept.md')));

  assert.deepEqual(plan, { reload: keys('kept.md'), stale: [], removed: keys('gone.md', 'idle.md'), added: [] });
});

test('reloadPlan adds the sections of newly changed files, in or out of the window, without reloading them', () => {
  const before = [section('a.md')];
  const after = [section('a.md'), section('new.md'), section('far.md')];

  const plan = reloadPlan({ sections: before, loaded: new Set(keys('a.md')) }, after, new Set(keys('a.md', 'new.md')));

  assert.deepEqual([plan.reload, plan.stale, plan.added.map(({ key }) => key)], [keys('a.md'), [], keys('new.md', 'far.md')]);
});

test('sectionKey is the key of a change\'s section', () => {
  const copy = change('src/app/copy.txt', { oldPath: 'src/app/main.txt' });

  assert.equal(sectionKey(copy), sections([copy]).sections[0].key);
});

test('a click, a line selection or Comment in a section reports that section', () => {
  const listed = keys('a.md', 'b.md');

  for (const type of ['click', 'select', 'comment']) {
    assert.equal(reportedKey(keys('a.md')[0], { type, key: keys('b.md')[0] }, listed), keys('b.md')[0], type);
    assert.equal(reportedKey(null, { type, key: keys('a.md')[0] }, listed), keys('a.md')[0], type);
  }
});

test('a target with a file, a note\'s or a comment\'s reveal, and the editor opening on a file report that file\'s section', () => {
  const listed = keys('a.md', 'b.md');

  for (const type of ['target', 'reveal', 'editor']) assert.equal(reportedKey(keys('a.md')[0], { type, key: keys('b.md')[0] }, listed), keys('b.md')[0], type);
});

test('another version, the uncommitted changes or another range shown reports no section', () => {
  assert.equal(reportedKey(keys('a.md')[0], { type: 'place' }, keys('a.md')), null);
});

test('scrolling keeps the reported section, and none stays none', () => {
  assert.equal(reportedKey(keys('a.md')[0], { type: 'scroll' }, keys('a.md', 'b.md')), keys('a.md')[0]);
  assert.equal(reportedKey(null, { type: 'scroll' }, keys('a.md')), null);
});

test('the reported file leaving the changes reports no section', () => {
  assert.equal(reportedKey(keys('gone.md')[0], { type: 'changes' }, keys('kept.md')), null);
  assert.equal(reportedKey(keys('kept.md')[0], { type: 'changes' }, keys('kept.md')), keys('kept.md')[0]);
});

test('a section that isn\'t listed doesn\'t become the reported one', () => {
  assert.equal(reportedKey(keys('a.md')[0], { type: 'click', key: keys('gone.md')[0] }, keys('a.md')), null);
});

test('while the changes load, the reported section stays and an event still moves it', () => {
  assert.equal(reportedKey(keys('a.md')[0], { type: 'changes' }, null), keys('a.md')[0]);
  assert.equal(reportedKey(keys('a.md')[0], { type: 'target', key: keys('b.md')[0] }, null), keys('b.md')[0]);
});

test('an unknown event is refused, naming the expected ones', () => {
  assert.throws(() => reportedKey(null, { type: 'hover', key: keys('a.md')[0] }, keys('a.md')), /expected one of click, select/);
});

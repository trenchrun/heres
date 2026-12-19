import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { emptyState, foldItems, itemOfRow, leafDiff, leafKey, proseDiff, wholeSides } from '../js/prose-diff.js';
import { textPatch } from '../js/text-patch.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const book = loadFixtures('book');
const app = loadFixtures('app');

function patch(...lines) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const header = `@@ -${oldCount === 0 ? 0 : 1},${oldCount} +${newCount === 0 ? 0 : 1},${newCount} @@`;
  return parsePatch(['diff --git a/f.md b/f.md', '--- a/f.md', '+++ b/f.md', header, ...lines, ''].join('\n'))[0];
}

const items = (...lines) => proseDiff(patch(...lines), 'markdown').items;
const shape = (list) => list.map((item) => [item.kind, item.rows]);
const text = (runs) => runs.map((run) => run.text).join('');
const marked = (segments) => segments.map((segment) => [segment.op, text(segment.runs)]);

function recordedProse(subject, path, kind) {
  const { diff } = recordedDiff(book, subject, path, { full: true });
  return proseDiff(findPatch(parsePatch(diff), path), kind);
}

test('a patch whose hunk doesn\'t start at line 1, or with two hunks, doesn\'t hold the whole file', () => {
  const later = parsePatch('diff --git a/f.md b/f.md\n--- a/f.md\n+++ b/f.md\n@@ -5,2 +5,2 @@\n a\n-b\n+c\n')[0];
  const two = parsePatch('diff --git a/f.md b/f.md\n--- a/f.md\n+++ b/f.md\n@@ -1,1 +1,1 @@\n-a\n+b\n@@ -9,1 +9,1 @@\n-c\n+d\n')[0];

  assert.deepEqual(proseDiff(later, 'markdown'), { whole: false });
  assert.deepEqual(proseDiff(two, 'markdown'), { whole: false });
  assert.deepEqual(proseDiff({ ...patch(' a'), binary: true, hunks: [] }, 'markdown'), { whole: false });
});

test('a patch without hunks holds the whole, empty file', () => {
  assert.deepEqual(proseDiff({ ...patch(' a'), hunks: [] }, 'markdown'), { whole: true, status: 'changed', items: [] });
});

test('blocks joined by a context line are unchanged when their lines are equal, else changed with word segments', () => {
  const result = items(' # Title', ' ', '-The town was small and', '+The town was tiny and', ' quiet.');

  assert.deepEqual(shape(result), [
    ['unchanged', [0]],
    ['changed', [2, 3, 4]],
  ]);
  assert.equal(result[0].block.type, 'heading');
  assert.deepEqual(marked(result[1].segments), [
    ['equal', 'The town was '],
    ['delete', 'small'],
    ['insert', 'tiny'],
    ['equal', ' and quiet.'],
  ]);
  assert.deepEqual([result[1].old.lines, result[1].new.lines, result[1].formatting, result[1].cells], [[3, 4], [3, 4], false, null]);
});

test('blocks in no group are removed or added, and blank lines belong to no item', () => {
  const result = items(' First.', ' ', '-A dog ran the quay.', '-', ' Last.', '+', '+At the top, the house.');

  assert.deepEqual(shape(result), [
    ['unchanged', [0]],
    ['removed', [2]],
    ['unchanged', [4]],
    ['added', [6]],
  ]);
});

test('a split paragraph pairs its first part and adds the second', () => {
  const result = items(' One two three.', '-Four five six.', '+', '+Four five six.');

  assert.deepEqual(shape(result), [
    ['changed', [0, 1]],
    ['added', [3]],
  ]);
  assert.deepEqual(marked(result[0].segments), [
    ['equal', 'One two three.'],
    ['delete', ' Four five six.'],
  ]);
});

test('between groups, the k-th removed and added blocks pair when their words are at least 40% alike', () => {
  const result = items(' Intro.', ' ', '-The harbour woke before the town.', '+The harbour woke long before the town.', ' ', ' End.');

  assert.deepEqual(shape(result), [
    ['unchanged', [0]],
    ['changed', [2, 3]],
    ['unchanged', [5]],
  ]);
});

test('a rewritten paragraph under the similarity threshold is removed and added', () => {
  const result = items(' Intro.', ' ', '-By evening the wind had dropped.', '+Gulls circled; nobody spoke.');

  assert.deepEqual(shape(result), [
    ['unchanged', [0]],
    ['removed', [2]],
    ['added', [3]],
  ]);
});

test('a block whose type changes is removed and added', () => {
  const result = items(' Intro.', ' ', '-Things to ask about:', '+## Things to ask about');

  assert.deepEqual(
    result.map((item) => [item.kind, item.block.type]),
    [
      ['unchanged', 'paragraph'],
      ['removed', 'paragraph'],
      ['added', 'heading'],
    ],
  );
});

test('pairs come before removed blocks, and removed before added ones', () => {
  const result = items(' Intro.', '-', '-Old one.', '-', '-Old two.', '+', '+Old one, changed.', '+', '+Brand new.', '+', '+Another.');

  assert.deepEqual(
    result.map((item) => item.kind),
    ['unchanged', 'changed', 'removed', 'added', 'added'],
  );
});

test('table rows with the same cell count compare cell by cell', () => {
  const result = items(' | a | b |', ' | - | - |', '-| 1 | 2 |', '+| 1 | 3 |', ' | x | y |');

  assert.deepEqual(shape(result), [
    ['unchanged', [0, 1]],
    ['changed', [2, 3]],
    ['unchanged', [4]],
  ]);
  assert.equal(result[1].segments, null);
  assert.deepEqual(result[1].cells.map(marked), [
    [['equal', '1']],
    [
      ['delete', '2'],
      ['insert', '3'],
    ],
  ]);
});

test('table rows with different cell counts are removed and added', () => {
  const result = items('-| a | b |', '-| - | - |', '+| a | b | c |', '+| - | - | - |', ' ', ' After.');

  assert.deepEqual(shape(result), [
    ['removed', [0, 1]],
    ['added', [2, 3]],
    ['unchanged', [5]],
  ]);
});

test('a code block\'s segments come from its code text', () => {
  const [code] = items(' ```text', ' Tides', '-High: 05:12', '+High: 05:30', ' ```');

  assert.equal(code.kind, 'changed');
  assert.deepEqual(marked(code.segments), [
    ['equal', 'Tides\nHigh: 05:'],
    ['delete', '12'],
    ['insert', '30'],
  ]);
});

test('a pair whose words are equal but whose formatting changed is marked as formatting, with one equal segment', () => {
  const [, pair] = items(' Intro.', ' ', '-She was *still* unsure about the last one.', '+She was *still* unsure about the **last** one.');

  assert.equal(pair.formatting, true);
  assert.deepEqual(pair.segments, [
    {
      op: 'equal',
      runs: [{ text: 'She was ' }, { text: 'still', em: true }, { text: ' unsure about the ' }, { text: 'last', strong: true }, { text: ' one.' }],
    },
  ]);
});

test('a rewrapped paragraph without word changes has no marked segment and no formatting mark', () => {
  const [, pair] = items(' Intro.', ' ', '-one two three', '-four five', '+one two', '+three four five');

  assert.deepEqual([pair.kind, pair.formatting, marked(pair.segments)], ['changed', false, [['equal', 'one two three four five']]]);
});

test('a rewrapped plain-text paragraph keeps the new line breaks in one equal segment', () => {
  const result = proseDiff(patch('-one two three', '-four five', '+one two', '+three four five'), 'text').items;

  assert.deepEqual(marked(result[0].segments), [['equal', 'one two\nthree four five']]);
});

test('a whitespace-only change between words is equal', () => {
  const [, pair] = items(' Intro.', ' ', '-one  two three', '+one two three!');

  assert.deepEqual(marked(pair.segments), [
    ['equal', 'one two three'],
    ['insert', '!'],
  ]);
});

test('an image without alt text stays in the segment its place falls in', () => {
  const [, pair] = items(' Intro.', ' ', '-![](a.png) old words', '+![](a.png) new words');

  assert.deepEqual(pair.segments, [
    { op: 'equal', runs: [{ text: '', image: { src: 'a.png', title: null } }, { text: ' ' }] },
    { op: 'delete', runs: [{ text: 'old' }] },
    { op: 'insert', runs: [{ text: 'new' }] },
    { op: 'equal', runs: [{ text: ' words' }] },
  ]);
});

test('a block over 20,000 characters is removed and added rather than paired', () => {
  const long = 'word '.repeat(4001);
  const result = items(' Intro.', ' ', `-${long}old`, `+${long}new`);

  assert.deepEqual(
    result.map((item) => item.kind),
    ['unchanged', 'removed', 'added'],
  );
});

test('CRLF lines give the same items as LF lines', () => {
  const lines = [' # Title', ' ', '-Old words here', '+New words here', ' ', ' - item'];

  assert.deepEqual(items(...lines.map((line) => `${line}\r`)), items(...lines));
});

test('an added file\'s items are all added, and a deleted file\'s all removed', () => {
  assert.equal(proseDiff(patch('+# Title', '+', '+Text.'), 'markdown').status, 'added');
  assert.equal(proseDiff(patch('-# Title', '-', '-Text.'), 'markdown').status, 'removed');
  assert.equal(proseDiff(patch(' # Title', '+', '+Text.'), 'markdown').status, 'changed');
});

test('plain text paragraphs are runs of non-blank lines, kept as one run with their line breaks', () => {
  const result = proseDiff(patch(' Ada left in 1998.', ' She wrote monthly.', ' ', '-The pier was built in 1974.', '+The pier was rebuilt in 1981.'), 'text').items;

  assert.deepEqual(result[0], {
    kind: 'unchanged',
    block: { type: 'paragraph', runs: [{ text: 'Ada left in 1998.\nShe wrote monthly.' }], containers: [], lines: [1, 2] },
    rows: [0, 1],
  });
  assert.deepEqual(shape(result), [
    ['unchanged', [0, 1]],
    ['changed', [3, 4]],
  ]);
});

test('itemOfRow finds the item showing a row, else the nearest item before it, else the first', () => {
  const result = items(' First.', ' ', '-A dog ran the quay.', '-', ' Last.', '+', '+At the top, the house.');

  assert.equal(itemOfRow(result, 0), 0);
  assert.equal(itemOfRow(result, 2), 1);
  assert.equal(itemOfRow(result, 6), 3);
  assert.equal(itemOfRow(result, 3), 1, 'a blank line goes to the item before it');
  assert.equal(itemOfRow(result, 5), 2, 'a blank line goes to the item before it, by row');
  assert.equal(itemOfRow(items(' ', ' Text.'), 0), 0);
});

test('itemOfRow finds a folded row\'s fold', () => {
  const folded = foldItems(run('uuuuuuuuc'));

  assert.equal(itemOfRow(folded, 4), 2);
  assert.equal(itemOfRow(folded, 8), 5);
});

function run(kinds) {
  return [...kinds].map((kind, row) => (kind === 'u' ? { kind: 'unchanged', block: null, rows: [row] } : { kind: 'changed', rows: [row] }));
}

function folds(list) {
  return list.map((item) => (item.kind === 'fold' ? item.items.map((inner) => inner.rows[0]) : item.rows[0]));
}

test('a stretch at the document\'s start folds after its first two blocks, up to two blocks before a change', () => {
  assert.deepEqual(folds(foldItems(run('uuuuuuuuuuc'))), [0, 1, [2, 3, 4, 5, 6, 7], 8, 9, 10]);
});

test('a stretch at the document\'s end folds two blocks after a change, up to its last two blocks', () => {
  assert.deepEqual(folds(foldItems(run('cuuuuuuuuuu'))), [0, 1, 2, [3, 4, 5, 6, 7, 8], 9, 10]);
});

test('a stretch between changes folds what is more than two blocks from each, when that hides exactly four', () => {
  assert.deepEqual(folds(foldItems(run('cuuuuuuuuc'))), [0, 1, 2, [3, 4, 5, 6], 7, 8, 9]);
});

test('a stretch that would hide fewer than four blocks doesn\'t fold', () => {
  assert.deepEqual(folds(foldItems(run('cuuuuuuuc'))), [0, 1, 2, 3, 4, 5, 6, 7, 8]);
});

test('a kept row opens its block and splits the fold, each part folding only if it hides four', () => {
  const kinds = 'cuuuuuuuuuuuuuuc';

  assert.deepEqual(folds(foldItems(run(kinds), [7])), [0, 1, 2, [3, 4, 5, 6], 7, [8, 9, 10, 11, 12], 13, 14, 15]);
  assert.deepEqual(folds(foldItems(run(kinds), new Set([5]))), [0, 1, 2, 3, 4, 5, [6, 7, 8, 9, 10, 11, 12], 13, 14, 15]);
});

test('a document with no change folds nothing', () => {
  assert.deepEqual(folds(foldItems(run('uuuuuuuuuuuu'))), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
});

test('Tighten the opening chapter: changed words, a rewrap, a formatting change, a removed and an added paragraph', () => {
  const prose = recordedProse('Tighten the opening chapter', 'chapters/01-arrival.md', 'markdown');
  const [, , town, rewrap, bold, , , key, dog, , , top] = prose.items;

  assert.equal(prose.status, 'changed');
  assert.deepEqual(
    prose.items.map((item) => item.kind),
    ['unchanged', 'unchanged', 'changed', 'changed', 'changed', 'unchanged', 'unchanged', 'changed', 'removed', 'unchanged', 'unchanged', 'added'],
  );
  assert.deepEqual(marked(town.segments), [
    ['equal', 'The town was smaller than her mother had '],
    ['delete', 'described it'],
    ['insert', 'promised'],
    ['equal', ', a row of '],
    ['insert', 'slate-'],
    ['equal', 'grey houses leaning toward the water as if they were listening for something.'],
  ]);
  assert.deepEqual([rewrap.old.lines, rewrap.new.lines, rewrap.formatting, rewrap.segments.length], [[8, 9], [8, 10], false, 1]);
  assert.equal(rewrap.segments[0].op, 'equal');
  assert.equal(bold.formatting, true);
  assert.deepEqual(bold.segments[0].runs.find((run) => run.strong), { text: 'last', strong: true });
  assert.deepEqual(marked(key.segments), [
    ['equal', 'a '],
    ['insert', 'brass '],
    ['equal', 'key she had never'],
    ['insert', ' once'],
    ['equal', ' used'],
  ]);
  assert.match(text(dog.block.runs), /^A dog ran the length of the quay/);
  assert.match(text(top.block.runs), /^At the top, the house was waiting/);
});

test('Revise chapter two: a table cell, an added row, a checked task and a paragraph turned into a heading', () => {
  const prose = recordedProse('Revise chapter two', 'chapters/02-the-harbour.md', 'markdown');
  const rows = prose.items.filter((item) => (item.block ?? item.new).type === 'row');
  const task = prose.items.find((item) => item.kind === 'changed' && item.new.containers.at(-1)?.task === 'done');
  const removed = prose.items.filter((item) => item.kind === 'removed').map((item) => [item.block.type, text(item.block.runs)]);
  const added = prose.items.filter((item) => item.kind === 'added').map((item) => [item.block.type, text(item.block.runs ?? item.block.cells.flat())]);

  assert.deepEqual(
    rows.map((item) => item.kind),
    ['unchanged', 'unchanged', 'changed', 'unchanged', 'added'],
  );
  assert.deepEqual(rows[2].cells.map(marked), [
    [['equal', "Gull's Rest"]],
    [
      ['equal', '11:'],
      ['delete', '15'],
      ['insert', '45'],
    ],
    [['equal', 'Stone pier']],
  ]);
  assert.deepEqual(rows[4].block.cells.map(text), ['Night Mail', '22:05', 'North']);
  assert.deepEqual([task.old.containers.at(-1).task, task.formatting, marked(task.segments)], ['open', true, [['equal', 'post the letter to Ruth']]]);
  assert.deepEqual(removed, [['paragraph', 'Things to ask about:']]);
  assert.deepEqual(added.slice(1), [
    ['heading', 'Things to ask about'],
    ['paragraph', 'whether the roof still leaks'],
  ]);
});

test('Fix a date in the appendix: one changed entry between two folds', () => {
  const prose = recordedProse('Fix a date in the appendix', 'appendix.md', 'markdown');
  const folded = foldItems(prose.items);
  const changed = folded.filter((item) => item.kind === 'changed');

  assert.deepEqual(
    folded.map((item) => (item.kind === 'fold' ? item.items.length : item.kind)),
    ['unchanged', 'unchanged', 76, 'unchanged', 'unchanged', 'changed', 'unchanged', 'unchanged', 36, 'unchanged', 'unchanged'],
  );
  assert.deepEqual(marked(changed[0].segments), [
    ['equal', 'Entry 80: Logged on '],
    ['delete', '1'],
    ['insert', '11'],
    ['equal', ' May, wind from the north, two boats out.'],
  ]);
});

test('notes.txt in Tighten the opening chapter: a changed paragraph keeping its line break, and an added one', () => {
  const prose = recordedProse('Tighten the opening chapter', 'notes.txt', 'text');

  assert.deepEqual(shape(prose.items), [
    ['unchanged', [0, 1]],
    ['changed', [3, 4, 5]],
    ['unchanged', [7, 8]],
    ['added', [10, 11]],
  ]);
  assert.deepEqual(marked(prose.items[1].segments), [
    ['equal', 'The harbour has two piers: the old stone one\nand the ferry pier '],
    ['delete', 'built'],
    ['insert', 'rebuilt'],
    ['equal', ' in '],
    ['delete', '1974'],
    ['insert', '1981'],
    ['equal', '.'],
  ]);
});

test('the first version of notes.txt is an added file', () => {
  const prose = recordedProse('Start the book', 'notes.txt', 'text');

  assert.deepEqual([prose.status, prose.items.length], ['added', 3]);
});

function appProse(subject, path, kind = 'code') {
  const { diff } = recordedDiff(app, subject, path, { full: true });
  return proseDiff(findPatch(parsePatch(diff), path), kind, path);
}

const shown = (runs) => runs.map((run) => (run.code ? `\`${run.text}\`` : run.text)).join('');
const leafText = (leaf) => (leaf.type === 'row' ? leaf.cells.map(shown).join(' | ') : shown(leaf.runs));
const summary = (prose) => prose.items.map((item) => [item.kind, leafText(item.block ?? item.new)]);
const changes = (prose) => summary(prose).filter(([kind]) => kind !== 'unchanged');
const marks = (segments) => segments.map((segment) => [segment.op, shown(segment.runs)]);

function pathPatch(path, { added = false } = {}, ...lines) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const header = `@@ -${oldCount === 0 ? 0 : 1},${oldCount} +${newCount === 0 ? 0 : 1},${newCount} @@`;
  const heading = added ? ['new file mode 100644', '--- /dev/null'] : [`--- a/${path}`];
  return parsePatch([`diff --git a/${path} b/${path}`, ...heading, `+++ b/${path}`, header, ...lines, ''].join('\n'))[0];
}

test('the reminder\'s Swift texts that changed are changed with word segments, and a text whose code changed around it is unchanged', () => {
  const prose = appProse('Friendlier renewal reminder', 'ios/PetCover/RenewalView.swift');
  const [reminder] = prose.items;

  assert.deepEqual(changes(prose), [
    ['changed', 'Good news: `plan.petName` can stay covered. Renew by `renewsOn`.'],
    ['changed', 'Done! We\'ll email your receipt in a minute.'],
  ]);
  assert.deepEqual(marks(reminder.segments).slice(0, 4), [['delete', 'Your'], ['insert', 'Good'], ['equal', ' '], ['delete', 'cover']]);
  assert.equal(reminder.formatting, false);
  const bold = prose.items.find((item) => item.kind === 'unchanged' && leafText(item.block) === 'Thanks for being with us.');
  assert.deepEqual(bold.block.lines, [23, 23]);
  assert.ok(prose.items.every((item) => !leafText(item.block ?? item.new).includes('tapped')), 'the logger\'s message is no item');
});

test('the reminder\'s Python subject and body are changed, and its docstring is no item', () => {
  const prose = appProse('Friendlier renewal reminder', 'server/reminders.py');

  assert.deepEqual(prose.items.map((item) => [item.kind, (item.block ?? item.new).lines]), [
    ['changed', [9, 9]], ['changed', [20, 25]], ['unchanged', [28, 28]],
  ]);
  assert.deepEqual(marks(prose.items[0].segments), [
    ['delete', 'Your'], ['insert', 'Good'], ['equal', ' '], ['insert', 'news: you can renew your '], ['equal', 'pet\'s cover'],
    ['delete', ' is ending soon'],
  ]);
});

test('a text replacing another on a line the line diff pairs is changed in code, however unlike, and stays removed and added in Markdown', () => {
  const lines = [' const a = "Hello there.";', '-const b = "Your pet\'s cover is ending soon";', '+const b = "Good news: you can renew";'];
  const code = proseDiff(pathPatch('a.js', {}, ...lines), 'code', 'a.js');
  const markdown = proseDiff(patch(' First.', ' ', '-Your pet\'s cover is ending soon', '+Good news: you can renew'), 'markdown');

  assert.deepEqual(summary(code), [['unchanged', 'Hello there.'], ['changed', 'Good news: you can renew']]);
  assert.deepEqual(markdown.items.map((item) => item.kind), ['unchanged', 'removed', 'added']);
});

test('the German translations\' files are added, and the catalog gains a row for each German text', () => {
  const strings = appProse('Add German translations', 'ios/PetCover/de.lproj/Localizable.strings', 'translations');
  const android = appProse('Add German translations', 'android/app/src/main/res/values-de/strings.xml', 'translations');
  const catalog = appProse('Add German translations', 'ios/PetCover/Localizable.xcstrings', 'translations');

  assert.deepEqual([strings.status, strings.items.length, new Set(strings.items.map((item) => item.kind))], ['added', 6, new Set(['added'])]);
  assert.deepEqual([android.status, android.items.length, new Set(android.items.map((item) => item.kind))], ['added', 12, new Set(['added'])]);
  assert.deepEqual(changes(catalog), [
    ['added', '`%lld pets covered` | de · plural · one | `%lld` Tier versichert'],
    ['added', '`%lld pets covered` | de · plural · other | `%lld` Tiere versichert'],
    ['added', '`Get a quote` | de | Angebot anfordern'],
    ['added', '`renew.summary` | de | `%#@pets@` werden am `%@` verlängert'],
    ['added', '`renew.summary` | de · pets · plural · one | `%arg` Tier'],
    ['added', '`renew.summary` | de · pets · plural · other | `%arg` Tiere'],
    ['added', '`Thanks for being with us.` | de | Danke, dass Sie bei uns sind.'],
  ]);
  assert.equal(catalog.items.filter((item) => item.kind === 'unchanged').length, 9);
});

test('the renamed quote button: the catalog\'s key removed and added, the Android text changed in its text cell, and the TSX texts changed', () => {
  const catalog = appProse('Rename the quote button', 'ios/PetCover/Localizable.xcstrings', 'translations');
  const android = appProse('Rename the quote button', 'android/app/src/main/res/values/strings.xml', 'translations');
  const pricing = appProse('Rename the quote button', 'web/src/Pricing.tsx');

  assert.deepEqual(changes(catalog), [
    ['removed', '`Get a quote` | en | Get a quote'], ['removed', '`Get a quote` | de | Angebot anfordern'],
    ['added', '`See my price` | en | See my price'], ['added', '`See my price` | de | Meinen Preis ansehen'],
  ]);
  const [button] = android.items.filter((item) => item.kind !== 'unchanged');
  assert.deepEqual([button.kind, leafText(button.old), button.segments, button.formatting], ['changed', '`quote_button` | Get a quote', null, false]);
  assert.deepEqual(button.cells.map(marks), [
    [['equal', '`quote_button`']],
    [['delete', 'Get'], ['insert', 'See'], ['equal', ' '], ['delete', 'a'], ['insert', 'my'], ['equal', ' '], ['delete', 'quote'], ['insert', 'price']],
  ]);
  assert.deepEqual(changes(pricing), [['changed', 'See the price for your pet'], ['changed', 'See my price']]);
});

test('the price refactor\'s code files have every text unchanged', () => {
  for (const path of ['web/src/api.ts', 'server/prices.py']) {
    const prose = appProse('Refactor the price calculation', path);
    assert.ok(prose.items.length > 0 && prose.items.every((item) => item.kind === 'unchanged'), path);
  }
});

test('the book\'s build script, without shown text, has no items', () => {
  const { diff } = recordedDiff(book, 'Speed up the build script', 'build.js', { full: true });
  assert.deepEqual(proseDiff(findPatch(parsePatch(diff), 'build.js'), 'code', 'build.js'), { whole: true, status: 'changed', items: [] });
});

test('emptyState is none without items, unchanged when every item is, else null', () => {
  const { diff } = recordedDiff(book, 'Speed up the build script', 'build.js', { full: true });
  const build = proseDiff(findPatch(parsePatch(diff), 'build.js'), 'code', 'build.js');

  assert.deepEqual(
    [build, appProse('Refactor the price calculation', 'web/src/api.ts'), appProse('Rename the quote button', 'web/src/Pricing.tsx')].map(
      (prose) => emptyState(prose.items),
    ),
    ['none', 'unchanged', null],
  );
});

test('a translation side that can\'t be read gives the first failing side, its reason and its line', () => {
  const both = pathPatch('Localizable.strings', {}, ' "a" = "A";', '-"b" = ;', '+"b" "B";');
  const updated = pathPatch('Localizable.strings', {}, ' "a" = "A";', '-"b" = "B";', '+"b" = "B"');
  const added = pathPatch('strings.xml', { added: true }, '+<manifest/>');

  assert.deepEqual(proseDiff(both, 'translations', 'Localizable.strings'), { whole: true, error: { side: 'old', reason: 'expectedValue', line: 2 } });
  assert.deepEqual(proseDiff(updated, 'translations', 'Localizable.strings'), { whole: true, error: { side: 'new', reason: 'expectedSemicolon', line: 2 } });
  assert.deepEqual(proseDiff(added, 'translations', 'res/values/strings.xml'), { whole: true, error: { side: 'new', reason: 'notResources', line: 1 } });
});

test('an added translation file has no old side to read', () => {
  const file = pathPatch('Localizable.xcstrings', { added: true }, '+{ "sourceLanguage": "en", "strings": { "Hi": {} } }');
  const prose = proseDiff(file, 'translations', 'Localizable.xcstrings');

  assert.deepEqual([prose.status, summary(prose)], ['added', [['added', '`Hi` | en | Hi']]]);
});

test('wholeSides rebuilds a changed file\'s sides, each line with the hunk row showing it', () => {
  assert.deepEqual(wholeSides(patch(' # Title', '-old line', '+new line', '+added', ' end')), {
    old: { text: '# Title\nold line\nend\n', rows: [0, 1, 4] },
    new: { text: '# Title\nnew line\nadded\nend\n', rows: [0, 2, 3, 4] },
  });
});

test('wholeSides gives an added file an empty old side and a deleted file an empty new side', () => {
  assert.deepEqual(wholeSides(patch('+a', '+b')), { old: { text: '', rows: [] }, new: { text: 'a\nb\n', rows: [0, 1] } });
  assert.deepEqual(wholeSides(patch('-a', '-')), { old: { text: 'a\n\n', rows: [0, 1] }, new: { text: '', rows: [] } });
});

test('wholeSides drops each line\'s trailing CR', () => {
  assert.deepEqual(wholeSides(patch(' a\r', '-b\r', '+c\r')).new, { text: 'a\nc\n', rows: [0, 2] });
});

test('wholeSides is null for a patch with two hunks, and for a binary file', () => {
  const two = parsePatch('diff --git a/f.csv b/f.csv\n--- a/f.csv\n+++ b/f.csv\n@@ -1,1 +1,1 @@\n-a\n+b\n@@ -9,1 +9,1 @@\n-c\n+d\n')[0];

  assert.equal(wholeSides(two), null);
  assert.equal(wholeSides({ ...patch(' a'), binary: true, hunks: [] }), null);
});

const paragraph = (text, runs = [{ text }]) => ({ type: 'paragraph', runs, containers: [] });
const numbered = (leaves) => leaves.map((leaf, index) => ({ ...leaf, lines: [index + 1, index + 1], paragraph: index * 2 + 1 }));
const leafItems = (oldLeaves, newLeaves) => leafDiff(numbered(oldLeaves), numbered(newLeaves)).items;
const leafShape = (list) => list.map((item) => [item.kind, text((item.block ?? item.new).runs)]);
const first = paragraph('The policy covers vet fees.');
const last = paragraph('Call us to claim.');

test('leafDiff: equal sides are unchanged, each leaf on its own row', () => {
  const result = leafDiff(numbered([first, last]), numbered([first, last]));

  assert.deepEqual([result.whole, result.status], [true, 'changed']);
  assert.deepEqual(shape(result.items), [['unchanged', [0]], ['unchanged', [1]]]);
});

test('leafDiff: a word change between unchanged leaves is a changed pair with word segments', () => {
  const [, pair] = leafItems([first, paragraph('We pay within five working days.'), last], [first, paragraph('We pay within four working days.'), last]);

  assert.deepEqual([pair.kind, pair.formatting, pair.rows], ['changed', false, [1, 2]]);
  assert.deepEqual(marked(pair.segments), [['equal', 'We pay within '], ['delete', 'five'], ['insert', 'four'], ['equal', ' working days.']]);
});

test('leafDiff: a leaf whose words are equal but whose formatting changed is "Formatting changed"', () => {
  const plain = paragraph('Routine cleaning is not covered.');
  const bold = paragraph('', [{ text: 'Routine cleaning is not covered.', strong: true }]);
  const [, pair] = leafItems([first, plain, last], [first, bold, last]);

  assert.deepEqual([pair.kind, pair.formatting], ['changed', true]);
  assert.deepEqual(marked(pair.segments), [['equal', 'Routine cleaning is not covered.']]);
});

test('leafDiff: a heading\'s level change is a formatting change, and a type change is removed and added', () => {
  const heading = (level) => ({ type: 'heading', level, runs: [{ text: 'Dental cover' }], containers: [] });

  assert.deepEqual(leafShape(leafItems([heading(1), last], [heading(2), last])), [['changed', 'Dental cover'], ['unchanged', 'Call us to claim.']]);
  assert.deepEqual(leafShape(leafItems([heading(1), last], [paragraph('Dental cover'), last])), [
    ['removed', 'Dental cover'], ['added', 'Dental cover'], ['unchanged', 'Call us to claim.'],
  ]);
});

test('leafDiff: a list whose numbering style changed is a formatting change', () => {
  const item = (style) => {
    const list = { type: 'list', ordered: true, start: 1, style };
    return { type: 'paragraph', runs: [{ text: 'Keep the vet\'s report.' }], containers: [list, { type: 'item', task: null }] };
  };
  const [pair] = leafItems([item('i')], [item('a')]);

  assert.deepEqual([pair.kind, pair.formatting], ['changed', true]);
});

test('leafDiff: a picture whose part\'s CRC changed is a formatting change', () => {
  const logo = (crc) => paragraph('', [{ text: 'Paws & Claws logo', image: { src: 'word/media/image1.png', title: null, crc } }]);
  const [pair] = leafItems([logo(1234)], [logo(5678)]);

  assert.deepEqual([pair.kind, pair.formatting], ['changed', true]);
});

test('leafDiff: a renamed picture shows whole, the old one deleted and the new one inserted, among its paragraph\'s words', () => {
  const picture = (text, crc) => ({ text, image: { src: 'word/media/image1.png', title: null, crc } });
  const old = paragraph('', [{ text: 'Our logo: ' }, picture('Paws logo', 1), { text: ' above the address.' }]);
  const updated = paragraph('', [{ text: 'Our logo: ' }, picture('Paws logo in green', 2), { text: ' above our address.' }]);
  const [pair] = leafItems([old], [updated]);

  assert.deepEqual(pair.segments, [
    { op: 'equal', runs: [{ text: 'Our logo: ' }] },
    { op: 'delete', runs: [picture('Paws logo', 1)] },
    { op: 'insert', runs: [picture('Paws logo in green', 2)] },
    { op: 'equal', runs: [{ text: ' above ' }] },
    { op: 'delete', runs: [{ text: 'the' }] },
    { op: 'insert', runs: [{ text: 'our' }] },
    { op: 'equal', runs: [{ text: ' address.' }] },
  ]);
});

test('leafDiff: a picture whose name is the same stays whole in its equal words, in a row\'s cells too', () => {
  const picture = { text: 'Paws logo', image: { src: 'word/media/image1.png', title: null, crc: 1 } };
  const [pair] = leafItems([paragraph('', [picture, { text: ' Leeds' }])], [paragraph('', [picture, { text: ' York' }])]);
  const row = (city) => ({ type: 'row', header: false, cells: [[picture], [{ text: city }]], containers: [{ type: 'table', align: [null, null] }] });
  const [rowPair] = leafItems([row('Leeds')], [row('York')]);

  assert.deepEqual(pair.segments, [
    { op: 'equal', runs: [picture, { text: ' ' }] },
    { op: 'delete', runs: [{ text: 'Leeds' }] },
    { op: 'insert', runs: [{ text: 'York' }] },
  ]);
  assert.deepEqual(rowPair.cells[0], [{ op: 'equal', runs: [picture] }]);
});

test('Rendered Markdown still splits a picture\'s alt text by words', () => {
  const file = textPatch('![Paws logo](logo.png)\n', '![Paws logo in green](logo.png)\n');
  const [pair] = proseDiff(file, 'markdown').items;

  assert.deepEqual(pair.segments.map(({ op, runs }) => [op, runs.map((run) => run.text).join('')]), [['equal', 'Paws logo'], ['insert', ' in green']]);
});

test('leafDiff: removed and added leaves between unchanged ones pair when their words are alike, else stay removed and added', () => {
  const alike = leafItems([first, paragraph('Lines are open 8am to 6pm, Monday to Friday.'), last],
    [first, paragraph('Lines are open 8am to 8pm, Monday to Saturday.'), last]);
  const unlike = leafItems([first, paragraph('Our phone lines are open 8am to 6pm, Monday to Friday.'), last],
    [first, paragraph('Chat with us in the app at any time, day or night.'), last]);

  assert.deepEqual(alike.map((item) => item.kind), ['unchanged', 'changed', 'unchanged']);
  assert.deepEqual(leafShape(unlike), [
    ['unchanged', 'The policy covers vet fees.'],
    ['removed', 'Our phone lines are open 8am to 6pm, Monday to Friday.'],
    ['added', 'Chat with us in the app at any time, day or night.'],
    ['unchanged', 'Call us to claim.'],
  ]);
});

test('leafDiff: a leaf that moved shows as removed from its old place and added in its new one', () => {
  const [a, b, c] = ['One.', 'Two.', 'Three.'].map((words) => paragraph(words));

  assert.deepEqual(leafShape(leafItems([a, b, c], [b, c, a])), [['removed', 'One.'], ['unchanged', 'Two.'], ['unchanged', 'Three.'], ['added', 'One.']]);
});

test('leafDiff: a null old side is added, and a null new side removed', () => {
  const added = leafDiff(null, numbered([first, last]));
  const removed = leafDiff(numbered([first]), null);

  assert.deepEqual([added.status, shape(added.items)], ['added', [['added', [0]], ['added', [1]]]]);
  assert.deepEqual([removed.status, shape(removed.items)], ['removed', [['removed', [0]]]]);
});

test('leafDiff: each item\'s rows are the synthetic patch\'s rows, which foldItems keeps open', () => {
  const leaves = Array.from({ length: 12 }, (_, index) => paragraph(`Paragraph ${index + 1}.`));
  const changed = leaves.with(11, paragraph('Paragraph twelve.'));
  const result = leafDiff(numbered(leaves), numbered(changed)).items;

  assert.deepEqual(folds(foldItems(result)), [0, 1, [2, 3, 4, 5, 6, 7, 8], 9, 10, 11]);
  assert.deepEqual(folds(foldItems(result, [5])), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
});

test('leafKey is the same for equal leaves at other positions, with other paragraph numbers and list starts', () => {
  const item = (start, lines, number) => ({
    type: 'paragraph', runs: [{ text: 'Cosmetic treatment' }], containers: [{ type: 'list', ordered: true, start, style: 'A' }, { type: 'item', task: null }],
    lines, paragraph: number,
  });

  assert.equal(leafKey(item(3, [4, 4], 7)), leafKey(item(2, [9, 9], 12)));
  assert.notEqual(leafKey(item(3, [4, 4], 7)), leafKey({ ...item(3, [4, 4], 7), runs: [{ text: 'Cosmetic treatment', em: true }] }));
});

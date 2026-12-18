import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { colorOf, countsText, entryOfRow, groupEntries, pathLabels, settingsDiff } from '../js/settings-diff.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const data = loadFixtures('data');

function patch(path, lines, { added = false, removed = false } = {}) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const header = `@@ -${oldCount === 0 ? 0 : 1},${oldCount} +${newCount === 0 ? 0 : 1},${newCount} @@`;
  const paths = [added ? '--- /dev/null' : `--- a/${path}`, removed ? '+++ /dev/null' : `+++ b/${path}`];
  const mode = added ? ['new file mode 100644'] : removed ? ['deleted file mode 100644'] : [];
  return parsePatch([`diff --git a/${path} b/${path}`, ...mode, ...paths, header, ...lines, ''].join('\n'))[0];
}

// a patch whose old lines are all removed and new lines all added: old line n is row n - 1, new line n row n - 1 + the old line count
function rewrite(path, oldText, newText) {
  const lines = (text, mark) => (text === '' ? [] : text.replace(/\n$/, '').split('\n').map((line) => mark + line));
  return patch(path, [...lines(oldText, '-'), ...lines(newText, '+')]);
}

function diff(oldValue, newValue) {
  return settingsDiff(rewrite('a.json', JSON.stringify(oldValue, null, 2), JSON.stringify(newValue, null, 2)), 'a.json');
}

const named = (segment) => ('key' in segment ? segment.key : `[${segment.index}${segment.identity === null ? '' : ` ${segment.identity}`}]`);
const pathOf = (entry) => entry.path.map(named).join(' › ');
const shown = (value) => (value === null ? null : 'leaves' in value ? `${value.type} of ${value.count}` : value.text);
const summary = (result) => result.entries.map((entry) => `${entry.op} ${pathOf(entry)}: ${shown(entry.old)} → ${shown(entry.new)}`);

function recordedSettings(subject, path) {
  const { diff: text } = recordedDiff(data, subject, path, { full: true });
  return settingsDiff(findPatch(parsePatch(text), path), path);
}

test('objects compare by key, whatever their order', () => {
  assert.deepEqual(summary(diff({ a: 1, b: { c: 2, d: 3 } }, { b: { d: 3, c: 2 }, a: 1 })), []);
  assert.deepEqual(summary(diff({ a: 1, b: { c: 2 } }, { b: { c: 3 }, a: 1 })), ['changed b › c: 2 → 3']);
});

test('numbers compare by value, and integers beyond 2^53 by their digits', () => {
  const file = rewrite('a.json', '[1, 1.0, 1e3, 9007199254740993, 1e21]', '[1.0, 1, 1000, 9007199254740992, 1000000000000000000000]');
  const result = settingsDiff(file, 'a.json');

  assert.deepEqual(summary(result), ['changed [3]: 9007199254740993 → 9007199254740992']);
});

test('a number keeps its source text in the values shown', () => {
  const result = settingsDiff(rewrite('a.json', '{"rate": 1.50}', '{"rate": 1.75}'), 'a.json');

  assert.deepEqual(result.entries[0].old, { type: 'number', text: '1.50', color: null });
});

test('list items pair by each identity key, named by its value', () => {
  for (const key of ['id', 'key', 'name', 'slug', 'title']) {
    const before = [{ [key]: 'a', size: 1 }, { [key]: 'b', size: 2 }];
    const after = [{ [key]: 'b', size: 3 }, { [key]: 'a', size: 1 }];

    assert.deepEqual(summary(diff(before, after)), ['changed [0 b] › size: 2 → 3'], key);
  }
});

test('the first identity key all items hold, unique on each side, wins', () => {
  const before = [{ name: 'x', id: 1, size: 1 }, { name: 'x', id: 2, size: 2 }];
  const after = [{ name: 'x', id: 2, size: 2 }, { name: 'x', id: 1, size: 5 }];

  assert.deepEqual(summary(diff(before, after)), ['changed [1 1] › size: 1 → 5']);
});

test('a list whose identity values repeat, or that not every item holds, pairs by order', () => {
  const repeated = diff([{ name: 'x', size: 1 }, { name: 'x', size: 2 }], [{ name: 'x', size: 1 }, { name: 'x', size: 3 }]);
  const missing = diff([{ id: 'a', size: 1 }, { size: 2 }], [{ id: 'a', size: 1 }, { size: 3 }]);

  assert.deepEqual(summary(repeated), ['changed [1] › size: 2 → 3']);
  assert.deepEqual(summary(missing), ['changed [1] › size: 2 → 3']);
});

test('lists of scalars keep equal items by the shortest edit script and pair the rest k-th with k-th', () => {
  assert.deepEqual(summary(diff(['a', 'b', 'c', 'd'], ['a', 'x', 'c', 'd', 'e'])), ['changed [1]: b → x', 'added [4]: null → e']);
  assert.deepEqual(summary(diff(['a', 'b', 'c'], ['b', 'c'])), ['removed [0]: a → null']);
});

test('lists of objects without identity pair by order, comparing their contents', () => {
  const result = diff([{ size: 1 }, { size: 2, colour: 'red' }], [{ size: 1 }, { size: 2, colour: 'blue' }, { size: 4 }]);

  assert.deepEqual(summary(result), ['changed [1] › colour: red → blue', 'added [2]: null → object of 1']);
});

test('removed and added list items of different kinds don\'t pair', () => {
  assert.deepEqual(summary(diff(['a', 'b'], ['a', { b: 1 }])), ['removed [1]: b → null', 'added [1]: null → object of 1']);
});

test('a change of type is one changed entry', () => {
  assert.deepEqual(summary(diff({ a: '1', b: [1, 2] }, { a: 1, b: 'none' })), ['changed a: 1 → 1', 'changed b: array of 2 → none']);
  assert.deepEqual(diff({ a: '1' }, { a: 1 }).entries[0].old.type, 'string');
});

test('an added or removed group shows its first 20 settings, with paths from the group, and counts all', () => {
  const big = Object.fromEntries(Array.from({ length: 25 }, (_, index) => [`k${index}`, index]));
  const result = diff({ keep: 1 }, { keep: 1, big: { ...big, list: [{ id: 'z', on: true }] } });
  const [entry] = result.entries;

  assert.deepEqual([entry.op, entry.new.type, entry.new.count, entry.new.leaves.length], ['added', 'object', 27, 20]);
  assert.deepEqual(entry.new.leaves[0], { path: [{ key: 'k0' }], value: { type: 'number', text: '0', color: null } });
  assert.deepEqual(diff({ list: [{ id: 'z', on: true }] }, {}).entries[0].old.leaves.map((leaf) => leaf.path), [
    [{ index: 0, identity: 'z', old: 0, new: null }, { key: 'id' }],
    [{ index: 0, identity: 'z', old: 0, new: null }, { key: 'on' }],
  ]);
});

test('a list segment carries its item\'s position on each side, null on a side without it', () => {
  const lists = diff(
    { plans: [{ id: 'a', n: 1 }, { id: 'b', n: 2 }, { id: 'c', n: 3 }] },
    { plans: [{ id: 'b', n: 5 }, { id: 'a', n: 1 }, { id: 'd', n: 4 }] },
  );
  const segments = (entry) => entry.path.filter((segment) => 'index' in segment);

  assert.deepEqual(lists.entries.map((entry) => [entry.op, segments(entry)]), [
    ['changed', [{ index: 0, identity: 'b', old: 1, new: 0 }]],
    ['removed', [{ index: 2, identity: 'c', old: 2, new: null }]],
    ['added', [{ index: 2, identity: 'd', old: null, new: 2 }]],
  ]);
  const added = settingsDiff(patch('a.json', ['+["x", "y"]'], { added: true }), 'a.json');
  assert.deepEqual(added.entries.map((entry) => entry.path), [
    [{ index: 0, identity: null, old: null, new: 0 }], [{ index: 1, identity: null, old: null, new: 1 }],
  ]);
  assert.deepEqual(diff({}, { list: [{ id: 'z' }] }).entries[0].new.leaves[0].path, [{ index: 0, identity: 'z', old: null, new: 0 }, { key: 'id' }]);
});

test('entries follow the new order, each removed one after its old predecessor', () => {
  const result = diff({ a: 1, gone: 1, b: 1, c: 1, alsoGone: 1 }, { new: 1, a: 1, c: 2, b: 1 });

  assert.deepEqual(summary(result), ['added new: null → 1', 'removed gone: 1 → null', 'changed c: 1 → 2', 'removed alsoGone: 1 → null']);
});

test('two changed strings get inline word changes when either is over 60 characters or holds a line break', () => {
  const long = 'Simple pet insurance for cats, dogs and rabbits, with claims paid in days.';
  const before = { a: long, b: 'one\ntwo', c: 'short', d: 'x'.repeat(60) };
  const result = diff(before, { a: long.replace('days', 'weeks'), b: 'one\nthree', c: 'shorter', d: 'y'.repeat(60) });
  const [a, b, c, d] = result.entries;

  assert.deepEqual(a.inline.filter((segment) => segment.op !== 'equal'), [{ op: 'delete', old: [69, 73] }, { op: 'insert', new: [69, 74] }]);
  assert.deepEqual(b.inline.at(-1), { op: 'insert', new: [4, 9] });
  assert.deepEqual([c.inline, d.inline], [null, null]);
});

test('a string\'s length is counted in characters, not UTF-16 units', () => {
  const emoji = '😀'.repeat(31);

  assert.equal(diff({ a: emoji }, { a: `${emoji.slice(2)}🙂` }).entries[0].inline, null);
});

test('settings that only changed their formatting make no entry, and say so', () => {
  const result = settingsDiff(rewrite('a.json', '{"a": 1, "b": [1,2]}', '{\n  // a comment\n  "b": [1, 2,],\n  "a": 1.0\n}'), 'a.json');
  const same = settingsDiff(patch('a.json', [' {"a": 1}']), 'a.json');

  assert.deepEqual([result.status, result.formattingOnly, result.entries], ['changed', true, []]);
  assert.equal(same.formattingOnly, false);
});

test('an added file lists every setting as added, in document order, without groups', () => {
  const file = patch('a.yaml', ['+name: Paws', '+plans:', '+  - id: basic', '+    monthly: 9', '+empty: []'], { added: true });
  const result = settingsDiff(file, 'a.yaml');

  assert.equal(result.status, 'added');
  assert.deepEqual(summary(result), [
    'added name: null → Paws',
    'added plans › [0 basic] › id: null → basic',
    'added plans › [0 basic] › monthly: null → 9',
  ]);
  assert.deepEqual(result.entries.map((entry) => entry.rows), [[0], [2], [3]]);
  assert.deepEqual(result.counts, { changed: 0, added: 3, removed: 0 });
});

test('a removed file lists every setting as removed', () => {
  const result = settingsDiff(patch('a.json', ['-{"a": 1, "b": true}'], { removed: true }), 'a.json');

  assert.deepEqual([result.status, ...summary(result)], ['removed', 'removed a: 1 → null', 'removed b: true → null']);
});

test('a side that can\'t be read names the side, the reason and the line', () => {
  const broken = settingsDiff(rewrite('a.json', '{"a": 1}', '{\n"a": 1\n"b": 2}'), 'a.json');
  const yaml = settingsDiff(rewrite('a.yml', 'a: 1\n\tb: 2\n', 'a: 2\n'), 'a.yml');

  assert.deepEqual(broken, { whole: true, error: { side: 'new', reason: 'missingComma', line: 3 } });
  assert.deepEqual(yaml, { whole: true, error: { side: 'old', reason: 'tabIndentation', line: 2 } });
});

test('a patch without the whole file isn\'t read', () => {
  const file = parsePatch(['diff --git a/a.json b/a.json', '--- a/a.json', '+++ b/a.json', '@@ -4,1 +4,1 @@', '-1', '+2', ''].join('\n'))[0];

  assert.deepEqual(settingsDiff(file, 'a.json'), { whole: false });
});

test('an entry\'s rows are its key\'s and value\'s rows on both sides', () => {
  const file = patch('a.json', [' {', '-  "a": 1,', '+  "a": 2,', '   "b": {', '-    "c": [1]', '+    "c": [', '+      1, 2', '+    ]', '   }', ' }']);
  const { entries } = settingsDiff(file, 'a.json');

  assert.deepEqual(entries.map((entry) => [pathOf(entry), entry.rows]), [['a', [1, 2]], ['b › c › [1]', [6]]]);
});

test('entryOfRow finds the entry on a key\'s row or a value\'s row, else null', () => {
  const file = patch('a.yaml', [' a:', '-  b: |', '-    one', '+  b: |', '+    two', '   c: 1']);
  const { entries } = settingsDiff(file, 'a.yaml');

  assert.equal(entryOfRow(entries, 3), entries[0]);
  assert.equal(entryOfRow(entries, 4), entries[0]);
  assert.equal(entryOfRow(entries, 5), null);
});

test('groupEntries groups consecutive entries under the same parent path', () => {
  const result = diff({ a: { x: 1, y: 1 }, b: 1, c: { x: 1 } }, { a: { x: 2, y: 2 }, b: 2, c: { x: 2 } });
  const groups = groupEntries(result.entries);

  assert.deepEqual(groups.map((group) => [group.parent.map(named).join(' › '), group.entries.map(pathOf)]), [
    ['a', ['a › x', 'a › y']],
    ['', ['b']],
    ['c', ['c › x']],
  ]);
});

test('colorOf accepts hex, rgb(), rgba(), hsl() and hsla() colors, and refuses near misses', () => {
  const colors = ['#fff', '#FFFA', '#ff6600', '#ff660080', 'rgb(42, 157, 143)', 'rgba(42,157,143,0.5)', 'rgb(42 157 143 / 50%)', 'RGB(10%, 20%, 30%)',
    'hsl(120, 50%, 40%)', 'hsla(120, 50%, 40%, .3)', 'hsl(120 50% 40%)'];
  const misses = ['#ggg', '#ff666', '#ff6600 ', 'rgb(1,2)', 'rgb(1, 2, 3, 4, 5)', 'red', 'rgb(a, b, c)', 'hsl(120deg, 50%, 40%)', 'url(#fff)', ''];

  assert.deepEqual(colors.map(colorOf), colors);
  assert.deepEqual(misses.map(colorOf), misses.map(() => null));
});

test('a string\'s color is its colorOf, and other types have none', () => {
  const result = diff({ brand: '#ff6600', count: 1 }, { brand: 'tomato', count: 2 });

  assert.deepEqual(result.entries.map((entry) => [entry.old.color, entry.new.color]), [['#ff6600', null], [null, null]]);
});

test('Raise cat prices and add Premium: the price, the color, the plan added by id, the key removed', () => {
  const result = recordedSettings('Raise cat prices and add Premium', 'site/prices.json');

  assert.deepEqual(summary(result), [
    'changed prices › cats: 12 → 14',
    'changed colors › brand: #ff6600 → #00aa66',
    'added plans › [2 premium]: null → object of 3',
    'removed launchDiscount: 0.1 → null',
  ]);
  assert.deepEqual([result.entries[1].old.color, result.entries[1].new.color], ['#ff6600', '#00aa66']);
  assert.deepEqual(result.counts, { changed: 2, added: 1, removed: 1 });
});

test('Retitle the site: the title, the nav items by name, the folded scalar\'s words, and the values under merges', () => {
  const result = recordedSettings('Retitle the site and tidy settings', 'config/site.yaml');
  const description = result.entries.find((entry) => pathOf(entry) === 'description');

  assert.deepEqual(summary(result), [
    'changed title: Paws & Claws Insurance → Paws & Claws Pet Insurance',
    `changed description: ${description.old.text} → ${description.new.text}`,
    'removed nav › [1 Prices]: object of 2 → null',
    'added nav › [1 Plans and prices]: null → object of 2',
    'changed defaults › layout: page → article',
    'changed blog › layout: page → article',
    'changed help › layout: page → article',
  ]);
  assert.equal(result.entries[0].inline, null);
  assert.deepEqual(description.inline.filter((segment) => segment.op === 'insert').map((segment) => description.new.text.slice(...segment.new)), [
    'most ',
    'within three',
  ]);
  assert.deepEqual(result.entries.at(-2).rows, [23]);
});

test('Tidy settings: the JSONC value changed, its comment and trailing comma making no entry', () => {
  const result = recordedSettings('Retitle the site and tidy settings', '.vscode/settings.json');

  assert.deepEqual(summary(result), ['changed editor.tabSize: 2 → 4']);
});

test('Add breeds and a deploy file: the deploy file\'s second document is refused with its line', () => {
  const result = recordedSettings('Add breeds and a deploy file', 'deploy/app.yaml');

  assert.deepEqual(result, { whole: true, error: { side: 'new', reason: 'secondDocument', line: 8 } });
});

test('countsText names settings once, counting changed, added and removed settings in the one and other forms', () => {
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(countsText({ changed: 3, added: 1, removed: 0 }, words), '3 settings changed, 1 added');
    assert.equal(countsText({ changed: 1, added: 2, removed: 1 }, words), '1 setting changed, 2 added, 1 removed');
    assert.equal(countsText({ changed: 0, added: 1, removed: 2 }, words), '1 setting added, 2 removed');
    assert.equal(countsText({ changed: 0, added: 0, removed: 1 }, words), '1 setting removed');
  }
});

test('countsText is empty when nothing changed', () => {
  assert.equal(countsText({ changed: 0, added: 0, removed: 0 }, WORDS.plainWords), '');
});

test('pathLabels gives keys as written and items by their identity, else by position in each vocabulary', () => {
  const path = [{ key: 'plans' }, { index: 2, identity: null }, { key: 'price.monthly' }, { index: 0, identity: 'Basic' }];
  assert.deepEqual(pathLabels(path, WORDS.gitTerms), ['plans', '[2]', 'price.monthly', 'Basic']);
  assert.deepEqual(pathLabels(path, WORDS.plainWords), ['plans', 'item 3', 'price.monthly', 'Basic']);
});

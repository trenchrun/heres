import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SettingsError } from '../js/json-document.js';
import { parseYamlDocument } from '../js/yaml-document.js';

function refuses(reason, line) {
  return (error) => {
    assert.ok(error instanceof SettingsError, error.message);
    assert.deepEqual([error.reason, error.line], [reason, line], error.message);
    return true;
  };
}

// a tree as plain values, to compare what was read without the lines
function plain(node) {
  if (node.type === 'object') return Object.fromEntries(node.entries.map((entry) => [entry.key, plain(entry.value)]));
  if (node.type === 'array') return node.items.map(plain);
  if (node.type === 'null') return null;
  return node.value;
}

const yaml = (...rows) => parseYamlDocument(`${rows.join('\n')}\n`);

test('block mappings and sequences nest by indentation', () => {
  const tree = yaml('site:', '  title: Paws', '  tags:', '    - pets', '    - insurance', 'count: 2');

  assert.deepEqual(plain(tree), { site: { title: 'Paws', tags: ['pets', 'insurance'] }, count: 2 });
});

test('a sequence may sit at its key\'s indentation', () => {
  assert.deepEqual(plain(yaml('tags:', '- pets', '- insurance', 'count: 2')), { tags: ['pets', 'insurance'], count: 2 });
});

test('compact `- key:` maps and nested sequences read as items', () => {
  const tree = yaml('nav:', '  - name: Home', '    url: /', '  - - a', '    - b', '  -', '    name: Claims');

  assert.deepEqual(plain(tree), { nav: [{ name: 'Home', url: '/' }, ['a', 'b'], { name: 'Claims' }] });
});

test('plain, single-quoted and double-quoted scalars read with their escapes', () => {
  const tree = yaml(
    'plain: Paws & Claws:Insurance? no # a comment',
    "single: 'it''s # not a comment'",
    String.raw`double: "tab\there \"quoted\" \u00e9\x41 \U0001F600 \\"`,
    'url: https://example.com/a#b',
    "'quoted key': 1",
  );

  assert.deepEqual(plain(tree), {
    plain: 'Paws & Claws:Insurance? no',
    single: "it's # not a comment",
    double: 'tab\there "quoted" éA 😀 \\',
    url: 'https://example.com/a#b',
    'quoted key': 1,
  });
});

test('literal and folded block scalars read with each chomping indicator', () => {
  const tree = yaml(
    'clip: |', '  one', '  two', '', 'strip: |-', '  one', '', 'keep: |+', '  one', '', '',
    'folded: >', '  one', '  two', '', '  three', '    indented', '  four', 'last: 1',
  );

  assert.deepEqual(plain(tree), {
    clip: 'one\ntwo\n',
    strip: 'one',
    keep: 'one\n\n\n',
    folded: 'one two\nthree\n  indented\nfour\n',
    last: 1,
  });
});

test('a block scalar\'s explicit indentation keeps the spaces past it', () => {
  assert.deepEqual(plain(yaml('code: |2', '    indented', '  flush')), { code: '  indented\nflush\n' });
  assert.deepEqual(plain(yaml('- >1-', '  a', '  b')), [' a\n b']);
});

test('flow sequences and mappings nest and may run over several lines', () => {
  const tree = yaml('tags: [pets, "in, surance", [1, 2]]', 'map: {a: 1, b: [x, y],', '  c: {d: null},  # comment', '  e', '}', 'empty: [ ]');

  assert.deepEqual(plain(tree), { tags: ['pets', 'in, surance', [1, 2]], map: { a: 1, b: ['x', 'y'], c: { d: null }, e: null }, empty: [] });
  assert.deepEqual(tree.entries[1].value.lines, [2, 5]);
});

test('an alias resolves to its anchor\'s value', () => {
  const tree = yaml('base: &base', '  size: 2', 'colour: &c blue', 'copy: *base', 'list: [*c, *base]');

  assert.deepEqual(plain(tree), { base: { size: 2 }, colour: 'blue', copy: { size: 2 }, list: ['blue', { size: 2 }] });
});

test('a merge key adds the merged mapping\'s keys the mapping doesn\'t set, wherever it sets them', () => {
  const tree = yaml(
    'defaults: &d', '  layout: page', '  sidebar: false', 'blog:', '  <<: *d', '  sidebar: true', 'help:', '  title: Help', '  <<: [*d, {extra: 1}]',
  );

  assert.deepEqual(plain(tree).blog, { layout: 'page', sidebar: true });
  assert.deepEqual(tree.entries[1].value.entries.map((entry) => entry.key), ['layout', 'sidebar']);
  assert.deepEqual(plain(tree).help, { title: 'Help', layout: 'page', sidebar: false, extra: 1 });
});

test('tags are dropped, keeping the value', () => {
  assert.deepEqual(plain(yaml('a: !!str 12', 'b: !custom', '  c: 1', 'd: !!seq [x]')), { a: 12, b: { c: 1 }, d: ['x'] });
});

test('comments, blank lines, `---` and `...` around the one document are skipped', () => {
  assert.deepEqual(plain(yaml('# heading', '', '--- # start', 'a: 1  # one', '', '  # indented comment', 'b: 2', '...', '# after')), { a: 1, b: 2 });
  assert.deepEqual(plain(yaml('--- [1, 2]')), [1, 2]);
});

test('plain scalars follow the core schema', () => {
  const tree = yaml(
    '- ~', '- null', '- NULL', '-', '- true', '- False', '- TRUE', '- 12', '- -3', '- +7', '- 0x1F', '- 0o17', '- 1.5', '- .5', '- 1e3',
    '- .inf', '- -.Inf', '- .nan', '- 1_000', '- 2024-01-15', '- yes', '- 0.1.2',
  );

  assert.deepEqual(plain(tree), [
    null, null, null, null, true, false, true, 12, -3, 7, 31, 15, 1.5, 0.5, 1000, Infinity, -Infinity, NaN, '1_000', '2024-01-15', 'yes', '0.1.2',
  ]);
  assert.deepEqual([tree.items[10].text, tree.items[11].text], ['0x1F', '0o17']);
});

test('an empty value is null, and an empty document is a null node', () => {
  assert.deepEqual(plain(yaml('a:', 'b: ~')), { a: null, b: null });
  assert.equal(parseYamlDocument('# only a comment\n').type, 'null');
  assert.equal(parseYamlDocument('').type, 'null');
});

test('each node kind carries its lines: containers from their first entry to their last', () => {
  const tree = yaml('# top', 'a:', '  b: 1', '  c:', '    - x', '    - y', 'd: |', '  one', '  two', '', 'e: [1,', '  2]', 'f:');
  const [a, d, e, f] = tree.entries;

  assert.deepEqual(tree.lines, [2, 13]);
  assert.deepEqual([a.keyLines, a.value.lines], [[2, 2], [3, 6]]);
  assert.deepEqual(a.value.entries[1].value.lines, [5, 6]);
  assert.deepEqual(a.value.entries[1].value.items[1].lines, [6, 6]);
  assert.deepEqual(d.value.lines, [7, 9]);
  assert.deepEqual(e.value.lines, [11, 12]);
  assert.deepEqual(f.value.lines, [13, 13]);
});

test('an alias\'s node, and the entries a merge adds, take the alias\'s or the merge\'s line', () => {
  const tree = yaml('base: &b', '  size: 2', 'copy: *b', 'merged:', '  <<: *b');
  const [, copy, merged] = tree.entries;

  assert.deepEqual([copy.value.lines, copy.value.entries[0].keyLines, copy.value.entries[0].value.lines], [[3, 3], [3, 3], [3, 3]]);
  assert.deepEqual([merged.value.entries[0].keyLines, merged.value.entries[0].value.lines], [[5, 5], [5, 5]]);
});

test('each unsupported construct is refused with its line and reason', () => {
  const cases = [
    [['a: 1', '---', 'b: 2'], 'secondDocument', 2],
    [['a: 1', '...', 'b: 2'], 'secondDocument', 3],
    [['---', '---'], 'secondDocument', 2],
    [['%YAML 1.2', '---', 'a: 1'], 'directive', 1],
    [['a: 1', '? b', ': 2'], 'complexKey', 2],
    [['[a, b]: 1'], 'complexKey', 1],
    [['a: {[x]: 1}'], 'complexKey', 1],
    [['a:', '\tb: 1'], 'tabIndentation', 2],
    [['a: one', '  two'], 'multilinePlain', 2],
    [['- one', '  two'], 'multilinePlain', 2],
    [['a: [one', '  two]'], 'multilinePlain', 2],
    [['a: "one', '  two"'], 'multilineQuoted', 1],
    [["a: 'one"], 'multilineQuoted', 1],
    [['a: *missing'], 'unknownAlias', 1],
    [['a: &x [*x]'], 'unknownAlias', 1],
  ];
  for (const [rows, reason, line] of cases) assert.throws(() => yaml(...rows), refuses(reason, line), rows.join(' / '));
});

test('malformed documents are refused as bad indentation or an unclosed flow collection', () => {
  const cases = [
    [['a:', '    b: 1', '  c: 2'], 'badIndentation', 3],
    [['a: [1]', '  b: 2'], 'badIndentation', 2],
    [['a: b: c'], 'badIndentation', 1],
    [['- a', 'b: 1'], 'badIndentation', 2],
    [['a: "x" y'], 'badIndentation', 1],
    [['a: [1, 2', 'b: 3'], 'unclosedFlow', 1],
    [['a: {x: 1 y: 2}'], 'unclosedFlow', 1],
    [['a: [1,, 2]'], 'unclosedFlow', 1],
    [[String.raw`a: "\q"`], 'badEscape', 1],
  ];
  for (const [rows, reason, line] of cases) assert.throws(() => yaml(...rows), refuses(reason, line), rows.join(' / '));
});

test('nesting deeper than 1,000 levels is refused rather than overflowing the stack', () => {
  assert.equal(parseYamlDocument(`${'['.repeat(1000)}${']'.repeat(1000)}`).type, 'array');
  assert.throws(() => parseYamlDocument(`${'['.repeat(1001)}${']'.repeat(1001)}`), refuses('tooDeep', 1));
  assert.throws(() => parseYamlDocument(`${'- '.repeat(1001)}x`), refuses('tooDeep', 1));
});

test('aliases nested to expand past a million nodes are refused', () => {
  const rows = ['a0: &a0 [x, x, x, x, x, x, x, x, x, x]'];
  for (let level = 1; level < 8; level++) rows.push(`a${level}: &a${level} [${new Array(10).fill(`*a${level - 1}`).join(', ')}]`);

  assert.throws(() => yaml(...rows), refuses('aliasExpansion', 6));
});

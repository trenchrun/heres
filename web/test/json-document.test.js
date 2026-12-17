import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseJsonDocument, SettingsError } from '../js/json-document.js';

function refuses(reason, line) {
  return (error) => {
    assert.ok(error instanceof SettingsError, error.message);
    assert.deepEqual([error.reason, error.line], [reason, line], error.message);
    return true;
  };
}

test('every value type reads with its lines', () => {
  const tree = parseJsonDocument('{\n  "name": "Basic",\n  "monthly": 9.5,\n  "active": true,\n  "notes": null\n}\n');

  assert.deepEqual(tree, {
    type: 'object',
    entries: [
      { key: 'name', keyLines: [2, 2], value: { type: 'string', value: 'Basic', lines: [2, 2] } },
      { key: 'monthly', keyLines: [3, 3], value: { type: 'number', value: 9.5, text: '9.5', lines: [3, 3] } },
      { key: 'active', keyLines: [4, 4], value: { type: 'boolean', value: true, lines: [4, 4] } },
      { key: 'notes', keyLines: [5, 5], value: { type: 'null', lines: [5, 5] } },
    ],
    lines: [1, 6],
  });
});

test('a nested container\'s lines run from its opening to its closing line', () => {
  const tree = parseJsonDocument('{\n  "plans": [\n    { "id": "basic" },\n    {\n      "id": "plus"\n    }\n  ],\n  "tags": []\n}');
  const plans = tree.entries[0].value;

  assert.deepEqual(plans.lines, [2, 7]);
  assert.deepEqual(plans.items.map((item) => item.lines), [[3, 3], [4, 6]]);
  assert.deepEqual(plans.items[1].entries[0].keyLines, [5, 5]);
  assert.deepEqual(tree.entries[1].value, { type: 'array', items: [], lines: [8, 8] });
});

test('a value on a line after its key keeps its own line', () => {
  const tree = parseJsonDocument('{"a":\n\n  "b"}');

  assert.deepEqual(tree.entries[0].keyLines, [1, 1]);
  assert.deepEqual(tree.entries[0].value.lines, [3, 3]);
});

test('strings read every escape, surrogate pairs included', () => {
  const tree = parseJsonDocument(String.raw`["\"\\\/\b\f\n\r\t", "\u00e9\u20AC", "\ud83d\ude00", "caf\u00E9 ☕"]`);

  assert.deepEqual(tree.items.map((item) => item.value), ['"\\/\b\f\n\r\t', 'é€', '😀', 'café ☕']);
});

test('line and block comments are skipped, and a block comment\'s lines still count', () => {
  const tree = parseJsonDocument('{\n  // tab width\n  "a": 1, /* one\n  two */ "b": 2 // after\n}');

  assert.deepEqual(tree.entries.map((entry) => [entry.key, entry.keyLines[0]]), [['a', 3], ['b', 4]]);
});

test('trailing commas in objects and arrays are accepted', () => {
  const tree = parseJsonDocument('{"a": [1, 2,], "b": {"c": 3,},}');

  assert.deepEqual(tree.entries[0].value.items.map((item) => item.value), [1, 2]);
  assert.equal(tree.entries[1].value.entries.length, 1);
});

test('a byte order mark is dropped', () => {
  assert.deepEqual(parseJsonDocument('\ufeff"x"'), { type: 'string', value: 'x', lines: [1, 1] });
});

test('a duplicate key keeps its first position and its last value, as JSON.parse does', () => {
  const tree = parseJsonDocument('{\n"a": 1,\n"b": 2,\n"a": 3\n}');

  assert.deepEqual(tree.entries.map((entry) => [entry.key, entry.value.value, entry.keyLines[0]]), [['a', 3, 4], ['b', 2, 3]]);
});

test('a number keeps its source text, so an integer beyond 2^53 keeps its digits', () => {
  const tree = parseJsonDocument('[9007199254740993, -0.50, 1E+3]');

  assert.deepEqual(tree.items.map((item) => [item.text, item.value]), [['9007199254740993', 9007199254740992], ['-0.50', -0.5], ['1E+3', 1000]]);
});

test('scalar roots and surrounding whitespace read', () => {
  assert.deepEqual(parseJsonDocument('\n  42  \n'), { type: 'number', value: 42, text: '42', lines: [2, 2] });
});

test('each malformed document is refused with its reason and line', () => {
  const cases = [
    ['', 'emptyDocument', 1],
    ['  // only a comment\n', 'emptyDocument', 2],
    ['{\n"a": "open\n}', 'unclosedString', 2],
    ['{\n"a": 1,\n"b": 2\n', 'unclosedContainer', 1],
    ['[\n1,\n[2', 'unclosedContainer', 3],
    ['{\n"a": 1\n"b": 2\n}', 'missingComma', 3],
    ['[1 2]', 'missingComma', 1],
    ['{\n"a" 1\n}', 'missingColon', 2],
    ['{\n"a": yes\n}', 'bareWord', 2],
    ['{\nname: 1\n}', 'bareWord', 2],
    ['{"a": 1}\n{"b": 2}', 'textAfterValue', 2],
    ['[01]', 'badNumber', 1],
    ['[1.]', 'badNumber', 1],
    ['[-Infinity]', 'badNumber', 1],
    ['"\\x41"', 'badEscape', 1],
    ['[1,,2]', 'expectedValue', 1],
    ["['a']", 'expectedValue', 1],
    ['{,}', 'expectedKey', 1],
    ['{\n/* open\n', 'unclosedComment', 2],
  ];
  for (const [text, reason, line] of cases) assert.throws(() => parseJsonDocument(text), refuses(reason, line), JSON.stringify(text));
});

test('1,000 levels of nesting read, and 1,001 are refused rather than overflowing the stack', () => {
  const nested = (depth) => `${'['.repeat(depth)}${']'.repeat(depth)}`;

  assert.equal(parseJsonDocument(nested(1000)).type, 'array');
  assert.throws(() => parseJsonDocument(nested(1001)), refuses('tooDeep', 1));
});

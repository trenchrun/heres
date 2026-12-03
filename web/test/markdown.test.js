import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseMarkdown } from '../js/markdown.js';

const paragraph = (...lines) => ({ type: 'paragraph', lines: lines.map((line) => [{ text: line }]) });
const list = (ordered, start, ...items) => ({ type: 'list', ordered, start, items: items.map((lines) => lines.map((line) => [{ text: line }])) });
const runs = (line) => parseMarkdown(line)[0].lines[0];

test('a paragraph keeps each of its lines', () => {
  assert.deepEqual(parseMarkdown('First line\nsecond line'), [paragraph('First line', 'second line')]);
});

test('CRLF and CR line endings read as line breaks', () => {
  assert.deepEqual(parseMarkdown('one\r\ntwo\rthree'), [paragraph('one', 'two', 'three')]);
});

test('blank lines separate blocks', () => {
  assert.deepEqual(parseMarkdown('one\n\n \t\ntwo'), [paragraph('one'), paragraph('two')]);
});

test('a fence keeps its lines verbatim, Markdown and indentation included, until the closing fence', () => {
  const text = 'Before\n```\n  **not bold**\n\n- not a list\n```\nAfter';

  assert.deepEqual(parseMarkdown(text), [
    paragraph('Before'),
    { type: 'code', text: '  **not bold**\n\n- not a list' },
    paragraph('After'),
  ]);
});

test('a fence indented by up to three spaces opens a code block, and four spaces don\'t', () => {
  assert.deepEqual(parseMarkdown('   ```\ncode\n```\n    ```'), [{ type: 'code', text: 'code' }, paragraph('    ```')]);
});

test('an unterminated fence runs to the end of the text', () => {
  assert.deepEqual(parseMarkdown('```\nlet a = 1\n\nlet b = 2'), [{ type: 'code', text: 'let a = 1\n\nlet b = 2' }]);
});

test('the opening fence\'s info string is dropped', () => {
  assert.deepEqual(parseMarkdown('```swift title="a"\nlet a = 1\n```'), [{ type: 'code', text: 'let a = 1' }]);
});

test('bullet items of any marker form one list, after a paragraph without a blank line', () => {
  assert.deepEqual(parseMarkdown('Changes:\n- one\n* two\n+ three'), [paragraph('Changes:'), list(false, 1, ['one'], ['two'], ['three'])]);
});

test('a numbered list starts at its first item\'s number, with either marker', () => {
  assert.deepEqual(parseMarkdown('3. three\n4) four\n9. nine'), [list(true, 3, ['three'], ['four'], ['nine'])]);
});

test('a numbered item after bullet items starts a new list', () => {
  assert.deepEqual(parseMarkdown('- one\n1. first'), [list(false, 1, ['one']), list(true, 1, ['first'])]);
});

test('a line indented by two spaces continues the item above it, indentation removed', () => {
  assert.deepEqual(parseMarkdown('- one\n  more of one\n- two'), [list(false, 1, ['one', 'more of one'], ['two'])]);
});

test('a nested marker continues the item above it as text', () => {
  assert.deepEqual(parseMarkdown('- one\n  - nested\n    1. deeper'), [list(false, 1, ['one', '- nested', '1. deeper'])]);
});

test('a blank line between items of the same kind keeps the list going', () => {
  assert.deepEqual(parseMarkdown('1. one\n\n2. two'), [list(true, 1, ['one'], ['two'])]);
});

test('an unindented line after an item starts a paragraph', () => {
  assert.deepEqual(parseMarkdown('- one\nafter'), [list(false, 1, ['one']), paragraph('after')]);
});

test('an indented line after a blank line ends the list and starts a paragraph as typed', () => {
  assert.deepEqual(parseMarkdown('- one\n\n  after'), [list(false, 1, ['one']), paragraph('  after')]);
});

test('a code span of one backtick keeps its content verbatim', () => {
  assert.deepEqual(runs('Run `a * b * c` now'), [{ text: 'Run ' }, { text: 'a * b * c', code: true }, { text: ' now' }]);
});

test('a code span of two backticks holds single backticks and closes at the next run of two', () => {
  assert.deepEqual(runs('``a ` *b*``'), [{ text: 'a ` *b*', code: true }]);
});

test('double asterisks and double underscores make text strong', () => {
  assert.deepEqual(runs('**one** and __two__'), [{ text: 'one', strong: true }, { text: ' and ' }, { text: 'two', strong: true }]);
});

test('single asterisks and underscores emphasize text', () => {
  assert.deepEqual(runs('*one* and _two_'), [{ text: 'one', em: true }, { text: ' and ' }, { text: 'two', em: true }]);
});

test('strong and emphasis nest, and runs carry both flags', () => {
  assert.deepEqual(runs('**bold *both* bold** ***all***'), [
    { text: 'bold ', strong: true },
    { text: 'both', strong: true, em: true },
    { text: ' bold', strong: true },
    { text: ' ' },
    { text: 'all', strong: true, em: true },
  ]);
});

test('a code span inside strong text carries the strong flag', () => {
  assert.deepEqual(runs('**see `a`**'), [{ text: 'see ', strong: true }, { text: 'a', code: true, strong: true }]);
});

test('underscores between letters or digits are text, as in snake_case', () => {
  assert.deepEqual(runs('snake_case and __init__ in v1_2 and naïve_é'), [
    { text: 'snake_case and ' },
    { text: 'init', strong: true },
    { text: ' in v1_2 and naïve_é' },
  ]);
});

test('a marker left unclosed at the end of the line is text', () => {
  assert.deepEqual(runs('2 * 3, **open and `tick'), [{ text: '2 * 3, **open and `tick' }]);
});

test('a marker doesn\'t pair across lines', () => {
  assert.deepEqual(parseMarkdown('*one\ntwo*'), [paragraph('*one', 'two*')]);
});

test('escapes stay as typed and the characters they escape are text', () => {
  assert.deepEqual(runs('\\*not em\\* and \\`not code\\`'), [{ text: '\\*not em\\* and \\`not code\\`' }]);
});

test('headings, links, images, quotes, tables and HTML stay as typed', () => {
  const lines = ['# Heading', 'A [link](https://example.com) and ![image](a.png)', '> quote', '| a | b |', '<b>html</b>'];

  assert.deepEqual(parseMarkdown(lines.join('\n')), [paragraph(...lines)]);
});

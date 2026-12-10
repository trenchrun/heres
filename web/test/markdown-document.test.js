import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseDocument } from '../js/markdown-document.js';

const paragraph = (text, lines, containers = []) => ({ type: 'paragraph', runs: [{ text }], containers, lines });
const leafTypes = (text) => parseDocument(text).map((leaf) => [leaf.type, leaf.lines]);

test('ATX headings of levels 1 to 6 drop their markers and closing sequence', () => {
  const leaves = parseDocument('# One\n\n###### Six ##\n\n#no space\n\n####### seven');

  assert.deepEqual(leaves.slice(0, 2), [
    { type: 'heading', level: 1, runs: [{ text: 'One' }], containers: [], lines: [1, 1] },
    { type: 'heading', level: 6, runs: [{ text: 'Six' }], containers: [], lines: [3, 3] },
  ]);
  assert.deepEqual(leaves.slice(2), [paragraph('#no space', [5, 5]), paragraph('####### seven', [7, 7])]);
});

test('a setext heading takes its paragraph\'s lines and its underline', () => {
  assert.deepEqual(parseDocument('Title\non two lines\n=====\n\nSub\n---'), [
    { type: 'heading', level: 1, runs: [{ text: 'Title on two lines' }], containers: [], lines: [1, 3] },
    { type: 'heading', level: 2, runs: [{ text: 'Sub' }], containers: [], lines: [5, 6] },
  ]);
});

test('a paragraph runs over its non-blank lines, with inline Markdown and soft breaks as spaces', () => {
  assert.deepEqual(parseDocument('\n\nThe harbour woke *before*\n  the town did.\n\n\nNext'), [
    { type: 'paragraph', runs: [{ text: 'The harbour woke ' }, { text: 'before', em: true }, { text: ' the town did.' }], containers: [], lines: [3, 4] },
    paragraph('Next', [7, 7]),
  ]);
});

test('fenced code keeps its info string and text, with backticks or tildes, and its lines cover the fences', () => {
  assert.deepEqual(parseDocument('```text\nTides\n  High: 05:12\n```\n\n~~~~\n```\nnot closed\n~~~~'), [
    { type: 'code', info: 'text', text: 'Tides\n  High: 05:12', containers: [], lines: [1, 4] },
    { type: 'code', info: '', text: '```\nnot closed', containers: [], lines: [6, 9] },
  ]);
});

test('a fence interrupts a paragraph, and an indented fence loses its indentation from its lines', () => {
  assert.deepEqual(parseDocument('Before\n  ```\n  code\n   more\n  ```'), [
    paragraph('Before', [1, 1]),
    { type: 'code', info: '', text: 'code\n more', containers: [], lines: [2, 5] },
  ]);
});

test('an unclosed fence runs to the end of the document, without the trailing blank lines', () => {
  assert.deepEqual(parseDocument('```js\nlet a = 1\n\nlet b = 2\n\n'), [
    { type: 'code', info: 'js', text: 'let a = 1\n\nlet b = 2', containers: [], lines: [1, 4] },
  ]);
});

test('indented code needs a blank line before it, and keeps inner blank lines', () => {
  assert.deepEqual(parseDocument('Text\n    still text\n\n    code\n\n      more\n\nafter'), [
    paragraph('Text still text', [1, 2]),
    { type: 'code', info: '', text: 'code\n\n  more', containers: [], lines: [4, 6] },
    paragraph('after', [8, 8]),
  ]);
});

test('thematic breaks of three or more dashes, asterisks or underscores are rules', () => {
  assert.deepEqual(leafTypes('***\n\n- - -\n\n___\n\n--'), [
    ['rule', [1, 1]],
    ['rule', [3, 3]],
    ['rule', [5, 5]],
    ['paragraph', [7, 7]],
  ]);
});

test('front matter runs from a line 1 of three dashes to the next, and only there', () => {
  assert.deepEqual(parseDocument('---\ntitle: The Harbour\ndraft: 2\n---\n\nText\n\n---\nnot: front matter\n---'), [
    { type: 'frontMatter', text: 'title: The Harbour\ndraft: 2', containers: [], lines: [1, 4] },
    paragraph('Text', [6, 6]),
    { type: 'rule', containers: [], lines: [8, 8] },
    { type: 'heading', level: 2, runs: [{ text: 'not: front matter' }], containers: [], lines: [9, 10] },
  ]);
});

test('three dashes on line 1 without a closing line are a rule', () => {
  assert.deepEqual(leafTypes('---\ntext'), [
    ['rule', [1, 1]],
    ['paragraph', [2, 2]],
  ]);
});

test('an HTML block runs to a blank line and is kept as text, a script among it', () => {
  assert.deepEqual(parseDocument('<div class="note">\n<script>alert(1)</script>\n</div>\n\n<!-- a comment -->\n\nText <b>bold</b>'), [
    { type: 'html', text: '<div class="note">\n<script>alert(1)</script>\n</div>', containers: [], lines: [1, 3] },
    { type: 'html', text: '<!-- a comment -->', containers: [], lines: [5, 5] },
    paragraph('Text <b>bold</b>', [7, 7]),
  ]);
});

test('a line starting with a script tag is an html leaf whose text is the line', () => {
  assert.deepEqual(parseDocument('<script>alert("x")</script>'), [
    { type: 'html', text: '<script>alert("x")</script>', containers: [], lines: [1, 1] },
  ]);
});

test('an HTML line doesn\'t interrupt a paragraph', () => {
  assert.deepEqual(leafTypes('Text\n<div>'), [['paragraph', [1, 2]]]);
});

test('a block quote\'s leaves carry a quote container, with lazy continuation lines', () => {
  const leaves = parseDocument('> The sea keeps what it is given,\nand returns it.\n>\n> # Heading');
  const quote = { type: 'quote' };

  assert.deepEqual(leaves, [
    paragraph('The sea keeps what it is given, and returns it.', [1, 2], [quote]),
    { type: 'heading', level: 1, runs: [{ text: 'Heading' }], containers: [quote], lines: [4, 4] },
  ]);
  assert.equal(leaves[0].containers[0], leaves[1].containers[0], 'the leaves of one quote share its container');
});

test('nested quotes give their leaves both containers, outermost first', () => {
  const leaves = parseDocument('> outer\n>\n> > inner\n\n> another');

  assert.deepEqual(
    leaves.map((leaf) => [leaf.runs[0].text, leaf.containers.length, leaf.lines]),
    [
      ['outer', 1, [1, 1]],
      ['inner', 2, [3, 3]],
      ['another', 1, [5, 5]],
    ],
  );
  assert.equal(leaves[0].containers[0], leaves[1].containers[0]);
  assert.notEqual(leaves[0].containers[0], leaves[2].containers[0], 'a blank line ends a quote');
});

test('a bullet list\'s items are item containers in one list container, nested by indentation', () => {
  const leaves = parseDocument('- the boathouse\n  - who has the other key\n  - when it was last opened\n- the lighthouse');
  const [boathouse, key, opened, lighthouse] = leaves;

  assert.deepEqual(
    leaves.map((leaf) => [leaf.runs[0].text, leaf.containers.map((container) => container.type), leaf.lines]),
    [
      ['the boathouse', ['list', 'item'], [1, 1]],
      ['who has the other key', ['list', 'item', 'list', 'item'], [2, 2]],
      ['when it was last opened', ['list', 'item', 'list', 'item'], [3, 3]],
      ['the lighthouse', ['list', 'item'], [4, 4]],
    ],
  );
  assert.deepEqual(boathouse.containers[0], { type: 'list', ordered: false, start: 1 });
  assert.equal(boathouse.containers[0], lighthouse.containers[0], 'one list');
  assert.notEqual(boathouse.containers[1], lighthouse.containers[1], 'two items');
  assert.equal(key.containers[1], boathouse.containers[1], 'the nested list is inside the first item');
  assert.equal(key.containers[2], opened.containers[2], 'one nested list');
});

test('an ordered list starts at its first number, and a change of marker starts a new list', () => {
  const leaves = parseDocument('3. three\n4. four\n\n- bullet\n+ plus');

  assert.deepEqual(leaves[0].containers[0], { type: 'list', ordered: true, start: 3 });
  assert.equal(leaves[0].containers[0], leaves[1].containers[0]);
  assert.notEqual(leaves[2].containers[0], leaves[3].containers[0]);
});

test('an item\'s paragraphs are leaves in its item container, its lines covering its marker', () => {
  const leaves = parseDocument('1. First paragraph\n   still first.\n\n   Second paragraph.\n2. Next');

  assert.deepEqual(
    leaves.map((leaf) => [leaf.runs[0].text, leaf.lines]),
    [
      ['First paragraph still first.', [1, 2]],
      ['Second paragraph.', [4, 4]],
      ['Next', [5, 5]],
    ],
  );
  assert.equal(leaves[0].containers[1], leaves[1].containers[1]);
  assert.equal(leaves[0].containers[0], leaves[2].containers[0], 'a blank line inside an item keeps the list going');
});

test('a list item interrupts a paragraph, but an ordered one only from 1', () => {
  assert.deepEqual(leafTypes('Errands:\n- post the letter'), [
    ['paragraph', [1, 1]],
    ['paragraph', [2, 2]],
  ]);
  assert.deepEqual(leafTypes('She left in\n1998. Then wrote.'), [['paragraph', [1, 2]]]);
});

test('task items carry their state on the item container, without the box in their text', () => {
  const leaves = parseDocument('- [ ] buy bread\n- [x] find the café\n- [X] done\n- plain');

  assert.deepEqual(
    leaves.map((leaf) => [leaf.runs[0].text, leaf.containers[1].task]),
    [
      ['buy bread', 'open'],
      ['find the café', 'done'],
      ['done', 'done'],
      ['plain', null],
    ],
  );
});

test('a table gives a row per line in a table container with the delimiter row\'s alignment', () => {
  const leaves = parseDocument('| Ship | Arrives | Berth | Note |\n| :--- | ---: | :---: | --- |\n| Morning *Star* | 06:40 | North |\n| a \\| b | 1 | 2 | 3 | 4 |');
  const table = { type: 'table', align: ['left', 'right', 'center', null] };

  assert.deepEqual(leaves, [
    { type: 'row', header: true, cells: [[{ text: 'Ship' }], [{ text: 'Arrives' }], [{ text: 'Berth' }], [{ text: 'Note' }]], containers: [table], lines: [1, 2] },
    { type: 'row', header: false, cells: [[{ text: 'Morning ' }, { text: 'Star', em: true }], [{ text: '06:40' }], [{ text: 'North' }], []], containers: [table], lines: [3, 3] },
    { type: 'row', header: false, cells: [[{ text: 'a | b' }], [{ text: '1' }], [{ text: '2' }], [{ text: '3' }]], containers: [table], lines: [4, 4] },
  ]);
  assert.equal(leaves[0].containers[0], leaves[2].containers[0]);
});

test('a table ends at a blank line, and a delimiter row of another cell count makes no table', () => {
  assert.deepEqual(leafTypes('a | b\n--- | ---\nc | d\n\nafter\n\nx | y\n--- | --- | ---'), [
    ['row', [1, 2]],
    ['row', [3, 3]],
    ['paragraph', [5, 5]],
    ['paragraph', [7, 8]],
  ]);
});

test('link reference definitions make no leaf and resolve reference links anywhere in the document', () => {
  assert.deepEqual(parseDocument('The [museum][museum] and [Office].\n\n[museum]: https://example.com/museum\n[office]: <https://example.com/o> "The office"'), [
    {
      type: 'paragraph',
      runs: [
        { text: 'The ' },
        { text: 'museum', link: 'https://example.com/museum' },
        { text: ' and ' },
        { text: 'Office', link: 'https://example.com/o' },
        { text: '.' },
      ],
      containers: [],
      lines: [1, 1],
    },
  ]);
});

test('CRLF line endings give the same leaves as LF', () => {
  const text = '---\na: 1\n---\n\n# Title\n\n> quote\n\n- [x] item\n\n| a | b |\n| - | - |\n| c | d |\n\n```\ncode\n```\n';

  assert.deepEqual(parseDocument(text.replaceAll('\n', '\r\n')), parseDocument(text));
});

test('an empty document has no leaves', () => {
  assert.deepEqual(parseDocument(''), []);
  assert.deepEqual(parseDocument('\n\n  \n'), []);
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { attachmentUrl, NotebookError, outputKey, parseNotebook } from '../js/notebook.js';

const PNG = 'iVBORw0KGgo=';

function notebook(cells, metadata = {}) {
  return JSON.stringify({ cells, metadata, nbformat: 4, nbformat_minor: 5 }, null, 1);
}

const code = (outputs, source = 'x') => ({ cell_type: 'code', execution_count: 1, metadata: {}, outputs, source });
const outputsOf = (...outputs) => parseNotebook(notebook([code(outputs)])).cells[0].outputs;
const display = (data) => ({ output_type: 'display_data', data, metadata: {} });

function refusal(text) {
  try {
    parseNotebook(text);
  } catch (error) {
    assert.ok(error instanceof NotebookError);
    return { reason: error.reason, line: error.line, field: error.field };
  }
  assert.fail('the notebook parsed');
}

test('a cell\'s source may be a string or a list of strings', () => {
  const { cells } = parseNotebook(notebook([
    { cell_type: 'markdown', id: 'a', metadata: {}, source: '# Title\n\nText' },
    { cell_type: 'raw', metadata: {}, source: ['line one\n', 'line two'] },
  ]));

  assert.deepEqual(cells.map((cell) => [cell.id, cell.type, cell.source]), [['a', 'markdown', '# Title\n\nText'], [null, 'raw', 'line one\nline two']]);
});

test('a code cell keeps its run count, else null', () => {
  const { cells } = parseNotebook(notebook([code([]), { ...code([]), execution_count: null }, { cell_type: 'markdown', source: '' }]));

  assert.deepEqual(cells.map((cell) => cell.count), [1, null, null]);
});

test('images become image outputs, by their first type in order', () => {
  assert.deepEqual(outputsOf(
    display({ 'text/plain': 'figure', 'image/png': `${PNG.slice(0, 6)}\n${PNG.slice(6)}\n` }),
    display({ 'image/gif': 'R0lG', 'image/jpeg': ['/9j/', '4AAQ'] }),
    { output_type: 'execute_result', execution_count: 2, data: { 'image/gif': 'R0lGODlh' }, metadata: {} },
  ), [
    { kind: 'image', type: 'image/png', base64: PNG },
    { kind: 'image', type: 'image/jpeg', base64: '/9j/4AAQ' },
    { kind: 'image', type: 'image/gif', base64: 'R0lGODlh' },
  ]);
});

test('an SVG becomes an image of its UTF-8 bytes in base64', () => {
  const lines = ['<svg xmlns="http://www.w3.org/2000/svg">\n', '<text>Größe</text>\n', '</svg>'];

  assert.deepEqual(outputsOf(display({ 'image/svg+xml': lines })), [
    { kind: 'image', type: 'image/svg+xml', base64: Buffer.from(lines.join('')).toString('base64') },
  ]);
});

test('Markdown, plain text and JSON become their outputs, before HTML', () => {
  assert.deepEqual(outputsOf(
    display({ 'text/html': '<b>x</b>', 'text/markdown': ['**x**\n', 'y'] }),
    display({ 'text/html': '<b>x</b>', 'text/plain': ['x\n', 'y'] }),
    display({ 'application/json': { b: [1, true], a: null } }),
  ), [
    { kind: 'markdown', text: '**x**\ny' },
    { kind: 'text', text: 'x\ny' },
    { kind: 'text', text: '{\n  "b": [\n    1,\n    true\n  ],\n  "a": null\n}' },
  ]);
});

test('HTML beside no shown type is unshown as HTML, and other types by their first type', () => {
  assert.deepEqual(outputsOf(
    display({ 'text/html': '<table></table>', 'application/javascript': 'x' }),
    display({ 'application/vnd.plotly.v1+json': {}, 'text/latex': '$x$' }),
    display({}),
    { output_type: 'pyout', text: 'x' },
  ), [
    { kind: 'unshown', reason: 'html', type: 'text/html' },
    { kind: 'unshown', reason: 'type', type: 'application/vnd.plotly.v1+json' },
    { kind: 'unshown', reason: 'type', type: null },
    { kind: 'unshown', reason: 'type', type: 'pyout' },
  ]);
});

test('consecutive streams of the same name merge', () => {
  const stream = (name, text) => ({ output_type: 'stream', name, text });

  assert.deepEqual(outputsOf(stream('stdout', 'a\n'), stream('stdout', ['b\n', 'c\n']), stream('stderr', 'warning\n'), stream('stdout', 'd')), [
    { kind: 'stream', name: 'stdout', text: 'a\nb\nc\n' },
    { kind: 'stream', name: 'stderr', text: 'warning\n' },
    { kind: 'stream', name: 'stdout', text: 'd' },
  ]);
});

test('an error keeps its name and value, and its traceback without terminal colors', () => {
  const traceback = [
    '\u001b[0;31m-----\u001b[0m', 'Cell \u001b[0;32mIn[7], line 1\u001b[0m\n\u001b[1;32m----> 1\u001b[0m x', '\u001b[0;31mKeyError\u001b[0m: \'Vet\'',
  ];

  assert.deepEqual(outputsOf({ output_type: 'error', ename: 'KeyError', evalue: '\'Vet\'', traceback }), [
    { kind: 'error', name: 'KeyError', value: '\'Vet\'', traceback: '-----\nCell In[7], line 1\n----> 1 x\nKeyError: \'Vet\'' },
  ]);
});

test('a Markdown cell\'s attachments map each name to its first image type', () => {
  const { cells } = parseNotebook(notebook([{
    cell_type: 'markdown',
    metadata: {},
    source: '![paw](attachment:paw%20print.png)',
    attachments: { 'paw print.png': { 'text/plain': 'paw', 'image/png': PNG }, 'notes.txt': { 'text/plain': 'x' } },
  }, code([])]));

  assert.deepEqual([...cells[0].attachments], [['paw print.png', { type: 'image/png', base64: PNG }]]);
  assert.equal(cells[1].attachments.size, 0);
});

test('attachmentUrl gives an attachment\'s data URL, decoding its name', () => {
  const cell = { attachments: new Map([['paw.png', { type: 'image/png', base64: PNG }], ['paw print.png', { type: 'image/gif', base64: 'R0lG' }]]) };

  assert.equal(attachmentUrl(cell, 'attachment:paw.png'), `data:image/png;base64,${PNG}`);
  assert.equal(attachmentUrl(cell, 'attachment:paw%20print.png'), 'data:image/gif;base64,R0lG');
  assert.equal(attachmentUrl(cell, 'attachment:cat.png'), null);
  assert.equal(attachmentUrl(cell, 'attachment:%E0%A4%A.png'), null);
  assert.equal(attachmentUrl(cell, 'images/paw.png'), null);
  assert.equal(attachmentUrl(cell, 'https://example.com/paw.png'), null);
});

test('the language comes from language_info, else the kernelspec', () => {
  const language = (metadata) => parseNotebook(notebook([], metadata)).language;

  assert.equal(language({ language_info: { name: 'python' }, kernelspec: { language: 'R' } }), 'python');
  assert.equal(language({ kernelspec: { language: 'R' } }), 'R');
  assert.equal(language({}), null);
});

test('each cell carries the lines of its JSON object', () => {
  const text = notebook([{ cell_type: 'markdown', metadata: {}, source: 'a' }, code([])]);
  const { cells } = parseNotebook(text);
  const lines = text.split('\n');

  assert.deepEqual(cells.map((cell) => cell.lines), [[3, 7], [8, 14]]);
  assert.deepEqual([lines[2], lines[6], lines[7], lines[13]], ['  {', '  },', '  {', '  }']);
});

test('a notebook that isn\'t JSON is refused with its line', () => {
  assert.deepEqual(refusal('{\n "cells": [\n  {,\n'), { reason: 'json', line: 3, field: null });
});

test('a notebook of another nbformat is refused', () => {
  assert.deepEqual(refusal(JSON.stringify({ nbformat: 3, nbformat_minor: 0, worksheets: [] })), { reason: 'version', line: null, field: null });
});

test('a notebook not of nbformat 4\'s shape is refused naming the first field that isn\'t', () => {
  assert.deepEqual(refusal('[]'), { reason: 'format', line: null, field: 'nbformat' });
  assert.deepEqual(refusal(JSON.stringify({ nbformat: 4, cells: {} })), { reason: 'format', line: null, field: 'cells' });
  assert.deepEqual(refusal(notebook([{ cell_type: 'markdown', metadata: {} }])), { reason: 'format', line: null, field: 'source' });
  assert.deepEqual(refusal(notebook([{ source: '' }])), { reason: 'format', line: null, field: 'cell_type' });
  assert.deepEqual(refusal(notebook([{ cell_type: 'heading', source: '' }])), { reason: 'format', line: null, field: 'cell_type' });
  assert.deepEqual(refusal(notebook([code([{ name: 'stdout', text: 'x' }])])), { reason: 'format', line: null, field: 'output_type' });
  assert.deepEqual(refusal(notebook([code([{ output_type: 'stream', name: 'stdout', text: 3 }])])), { reason: 'format', line: null, field: 'text' });
});

test('outputKey is equal for equal outputs and differs across kinds', () => {
  const [a, b, c, d] = outputsOf(
    { output_type: 'stream', name: 'stdout', text: 'x' },
    { output_type: 'error', ename: 'E', evalue: 'v', traceback: [] },
    display({ 'text/plain': 'x' }),
    display({ 'text/markdown': 'x' }),
  );
  const [again] = outputsOf({ output_type: 'stream', name: 'stdout', text: ['x'] });

  assert.equal(outputKey(a), outputKey(again));
  assert.equal(new Set([a, b, c, d].map(outputKey)).size, 4);
  assert.notEqual(outputKey({ kind: 'image', type: 'image/png', base64: PNG }), outputKey({ kind: 'image', type: 'image/gif', base64: PNG }));
});

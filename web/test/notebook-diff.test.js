import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { countsText, foldCells, notebookDiff } from '../js/notebook-diff.js';
import { textPatch } from '../js/text-patch.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const data = loadFixtures('data');

const notebook = (cells, metadata = {}) => `${JSON.stringify({ cells, metadata, nbformat: 4, nbformat_minor: 5 }, null, 1)}\n`;
const markdown = (id, source) => ({ cell_type: 'markdown', ...(id === null ? {} : { id }), metadata: {}, source });
const raw = (id, source) => ({ cell_type: 'raw', ...(id === null ? {} : { id }), metadata: {}, source });
const code = (id, source, outputs = [], count = 1) => ({
  cell_type: 'code', execution_count: count, ...(id === null ? {} : { id }), metadata: {}, outputs, source,
});
const stream = (text, name = 'stdout') => ({ output_type: 'stream', name, text });
const display = (data) => ({ output_type: 'display_data', data, metadata: {} });
const error = (ename, evalue) => ({ output_type: 'error', ename, evalue, traceback: [`${ename}: ${evalue}`] });

function file(oldText, newText) {
  return { ...textPatch(oldText ?? '', newText ?? ''), oldPath: oldText === null ? null : 'a.ipynb', newPath: newText === null ? null : 'a.ipynb' };
}

const diff = (oldCells, newCells) => notebookDiff(file(notebook(oldCells), notebook(newCells)));
const label = (item) => (item.kind === 'fold' ? `fold ${item.items.length}` : `${item.kind} ${(item.cell ?? item.new).source}`);
const labels = (items) => items.map(label);
const marked = (lines) => lines.map((line) => `${line.kind}${line.text}${line.noNewline ? '¶' : ''}`);

test('cells pair by id when every cell has a unique one, in the new order', () => {
  const result = diff([code('a', 'x'), code('b', 'y'), code('c', 'z')], [code('c', 'z'), code('a', 'x2'), code('b', 'y')]);
  const removed = diff([code('a', 'x'), code('b', 'y'), code('c', 'z')], [code('a', 'x'), code('c', 'z')]);

  assert.deepEqual(labels(result.items), ['unchanged z', 'changed x2', 'unchanged y']);
  assert.deepEqual(labels(removed.items), ['unchanged x', 'removed y', 'unchanged z']);
});

test('cells pair by order when an id is missing or repeated', () => {
  const missing = diff([code('a', 'one'), code('b', 'two')], [code('b', 'one'), code(null, 'two')]);
  const repeated = diff([code('a', 'one'), code('b', 'two')], [code('b', 'one'), code('b', 'two')]);

  assert.deepEqual(labels(missing.items), ['unchanged one', 'unchanged two']);
  assert.deepEqual(labels(repeated.items), ['unchanged one', 'unchanged two']);
});

test('between kept cells, removed and added cells of one type pair in order when their words are alike', () => {
  const result = diff(
    [markdown(null, 'Intro'), markdown(null, 'Apples are red.'), markdown(null, 'The cats were small.'), markdown(null, 'End')],
    [markdown(null, 'Intro'), markdown(null, 'Quantum fields vary.'), markdown(null, 'The cats were tiny.'), markdown(null, 'End')],
  );

  assert.deepEqual(labels(result.items), [
    'unchanged Intro', 'changed The cats were tiny.', 'removed Apples are red.', 'added Quantum fields vary.', 'unchanged End',
  ]);
});

test('cells of different types, or over 20,000 characters, don\'t pair by their words', () => {
  const long = 'word '.repeat(4_000);
  const types = diff([markdown(null, 'The cats were small.')], [raw(null, 'The cats were tiny.')]);
  const longer = diff([markdown(null, `${long}small`)], [markdown(null, `${long}tiny`)]);
  const shorter = diff([markdown(null, `${long.slice(5)}small`)], [markdown(null, `${long.slice(5)}tiny`)]);

  assert.deepEqual(types.items.map((item) => item.kind), ['removed', 'added']);
  assert.deepEqual(longer.items.map((item) => item.kind), ['removed', 'added']);
  assert.deepEqual(shorter.items.map((item) => item.kind), ['changed']);
});

test('a cell whose type changed shows as removed and added, even with its id', () => {
  const result = diff([markdown('a', 'x = 1')], [code('a', 'x = 1')]);

  assert.deepEqual(result.items.map((item) => [item.kind, item.cell.type]), [['removed', 'markdown'], ['added', 'code']]);
  assert.deepEqual(result.counts, { cellsChanged: 0, cellsAdded: 1, cellsRemoved: 1, outputsChanged: 0 });
});

test('run counts and metadata are ignored, and a notebook where only they changed says so', () => {
  const before = notebook([code('a', 'x', [stream('1\n')], 1), markdown('b', 'Text')], { language_info: { name: 'python', version: '3.12.2' } });
  const after = notebook([{ ...code('a', 'x', [stream('1\n')], 7), metadata: { collapsed: true } }, markdown('b', 'Text')],
    { language_info: { name: 'python', version: '3.12.4' } });
  const result = notebookDiff(file(before, after));
  const same = notebookDiff(file(before, before));

  assert.deepEqual(result.items.map((item) => item.kind), ['unchanged', 'unchanged']);
  assert.deepEqual(result.items[0].outputs, [{ kind: 'unchanged', output: { kind: 'stream', name: 'stdout', text: '1\n' } }]);
  assert.deepEqual([result.metadataOnly, same.metadataOnly], [true, false]);
  assert.deepEqual(result.counts, { cellsChanged: 0, cellsAdded: 0, cellsRemoved: 0, outputsChanged: 0 });
  assert.equal(result.language, 'python');
});

test('a changed Markdown cell carries the prose diff of its source', () => {
  const [item] = diff([markdown('a', '# Title\n\nThe cats were small.')], [markdown('a', '# Title\n\nThe cats were tiny.')]).items;

  assert.equal(item.source.kind, 'prose');
  assert.deepEqual(item.source.prose.items.map((block) => block.kind), ['unchanged', 'changed']);
});

test('a changed code cell carries its source\'s patch, and none when only its outputs changed', () => {
  const [lines] = diff([code('a', 'a = 1\nb = 2')], [code('a', 'a = 1\nb = 3')]).items;
  const [outputs] = diff([code('a', 'a', [stream('1')])], [code('a', 'a', [stream('2')])]).items;

  assert.equal(lines.source.kind, 'lines');
  assert.deepEqual(marked(lines.source.file.hunks[0].lines), [' a = 1', '-b = 2¶', '+b = 3¶']);
  assert.deepEqual([outputs.kind, outputs.source], ['changed', null]);
});

test('outputs keep the equal ones, pair the rest by kind in order, and add or remove the others', () => {
  const [item] = diff(
    [code('a', 'x', [stream('loaded\n'), display({ 'image/png': 'AAAA' }), display({ 'text/plain': 'total 12' }), error('KeyError', 'x')])],
    [code('a', 'x', [stream('loaded\n'), display({ 'image/png': 'BBBB' }), display({ 'text/plain': 'total 14' }), stream('warning\n', 'stderr')])],
  ).items;

  assert.deepEqual(item.outputs, [
    { kind: 'unchanged', output: { kind: 'stream', name: 'stdout', text: 'loaded\n' } },
    { kind: 'changed', old: { kind: 'image', type: 'image/png', base64: 'AAAA' }, new: { kind: 'image', type: 'image/png', base64: 'BBBB' }, segments: null },
    {
      kind: 'changed',
      old: { kind: 'text', text: 'total 12' },
      new: { kind: 'text', text: 'total 14' },
      segments: [{ op: 'equal', old: [0, 6], new: [0, 6] }, { op: 'delete', old: [6, 8] }, { op: 'insert', new: [6, 8] }],
    },
    { kind: 'removed', output: { kind: 'error', name: 'KeyError', value: 'x', traceback: 'KeyError: x' } },
    { kind: 'added', output: { kind: 'stream', name: 'stderr', text: 'warning\n' } },
  ]);
});

test('an error\'s word changes are its traceback\'s', () => {
  const [item] = diff([code('a', 'x', [error('KeyError', 'a')])], [code('a', 'x', [error('KeyError', 'b')])]).items;

  assert.deepEqual(item.outputs[0].segments, [{ op: 'equal', old: [0, 10], new: [0, 10] }, { op: 'delete', old: [10, 11] }, { op: 'insert', new: [10, 11] }]);
});

test('the counts count changed, added and removed cells, and changed, added and removed outputs of changed cells', () => {
  const result = diff(
    [code('a', 'x', [stream('1'), stream('e', 'stderr')]), code('b', 'y'), code('c', 'z', [stream('gone')])],
    [code('a', 'x', [stream('2')]), code('b', 'y2'), code('d', 'w', [stream('new')])],
  );

  assert.deepEqual(result.counts, { cellsChanged: 2, cellsAdded: 1, cellsRemoved: 1, outputsChanged: 2 });
});

test('each item carries the hunk rows of its cells\' lines', () => {
  const result = diff([code('a', 'x'), code('b', 'y')], [code('a', 'x'), code('b', 'y2'), code('c', 'z')]);
  const lines = file(notebook([code('a', 'x'), code('b', 'y')]), notebook([code('a', 'x'), code('b', 'y2'), code('c', 'z')])).hunks[0].lines;
  const shown = (item) => item.rows.map((row) => `${lines[row].kind}${lines[row].text.trim()}`);

  assert.ok(shown(result.items[0]).includes(' "id": "a",'));
  assert.ok(shown(result.items[1]).includes('-"source": "y"') && shown(result.items[1]).includes('+"source": "y2"'));
  assert.ok(shown(result.items[2]).includes('+"id": "c",'));
  assert.ok(shown(result.items[2]).every((line) => line[0] !== '-'));
});

test('each item carries its cell\'s number on each side, null on a side without it', () => {
  const result = diff([code('a', 'x'), code('b', 'y'), code('c', 'z')], [code('c', 'z'), code('a', 'x2'), code('d', 'w')]);
  const added = notebookDiff(file(null, notebook([code('a', 'x')])));

  assert.deepEqual(result.items.map((item) => [item.kind, item.numbers]), [
    ['unchanged', { old: 3, new: 1 }], ['changed', { old: 1, new: 2 }], ['removed', { old: 2, new: null }], ['added', { old: null, new: 3 }],
  ]);
  assert.deepEqual(added.items[0].numbers, { old: null, new: 1 });
});

test('an added and a deleted notebook list their cells as added and removed', () => {
  const text = notebook([markdown('a', 'Title'), code('b', 'x', [stream('1')])]);
  const added = notebookDiff(file(null, text));
  const removed = notebookDiff(file(text, null));

  assert.deepEqual([added.status, added.items.map((item) => item.kind)], ['added', ['added', 'added']]);
  assert.deepEqual([removed.status, removed.items.map((item) => item.kind)], ['removed', ['removed', 'removed']]);
  assert.deepEqual(added.counts, { cellsChanged: 0, cellsAdded: 2, cellsRemoved: 0, outputsChanged: 0 });
  assert.equal(diff([code('a', 'x')], [code('a', 'y')]).status, 'changed');
});

test('the language is the new side\'s, else the old side\'s', () => {
  const language = (before, after) => notebookDiff(file(notebook([], before), notebook([], after))).language;

  assert.equal(language({ kernelspec: { language: 'R' } }, { language_info: { name: 'python' } }), 'python');
  assert.equal(language({ kernelspec: { language: 'R' } }, {}), 'R');
  assert.equal(language({}, {}), null);
});

test('a side that can\'t be read is named with its reason', () => {
  const text = notebook([code('a', 'x')]);

  assert.deepEqual(notebookDiff(file('{\n "cells": [,\n', text)).error, { side: 'old', reason: 'json', line: 2, field: null });
  assert.deepEqual(notebookDiff(file(text, JSON.stringify({ nbformat: 3 }))).error, { side: 'new', reason: 'version', line: null, field: null });
  assert.deepEqual(notebookDiff(file(text, notebook([{ cell_type: 'code' }]))).error, { side: 'new', reason: 'format', line: null, field: 'source' });
});

test('a patch that doesn\'t hold the whole notebook isn\'t read', () => {
  const partial = parsePatch('diff --git a/a.ipynb b/a.ipynb\n--- a/a.ipynb\n+++ b/a.ipynb\n@@ -5,1 +5,1 @@\n-a\n+b\n')[0];

  assert.deepEqual(notebookDiff(partial), { whole: false });
  assert.deepEqual(notebookDiff({ ...partial, binary: true, hunks: [] }), { whole: false });
});

const cells = (count, changed) => Array.from({ length: count }, (_, index) => code(`c${index}`, `print(${index}${changed.includes(index) ? ' * 2' : ''})`));
const folded = (count, changed, keep) => {
  const { items } = diff(cells(count, []), cells(count, changed));
  return foldCells(items, keep?.(items)).map((item) => (item.kind === 'fold' ? `fold ${item.items.length}` : item.kind));
};

test('unchanged cells more than two from a change fold at the start, in the middle and at the end', () => {
  assert.deepEqual(folded(30, [8, 19]), [
    'unchanged', 'unchanged', 'fold 4', 'unchanged', 'unchanged', 'changed',
    'unchanged', 'unchanged', 'fold 6', 'unchanged', 'unchanged', 'changed',
    'unchanged', 'unchanged', 'fold 6', 'unchanged', 'unchanged',
  ]);
});

test('three cells don\'t fold, and a notebook without a change doesn\'t either', () => {
  assert.deepEqual(folded(8, [7]), [...new Array(7).fill('unchanged'), 'changed']);
  assert.deepEqual(folded(12, []), new Array(12).fill('unchanged'));
});

test('a cell showing a kept row stays open, splitting its fold', () => {
  assert.deepEqual(folded(40, [19], (items) => [items[30].rows[3]]), [
    'unchanged', 'unchanged', 'fold 15', 'unchanged', 'unchanged', 'changed',
    'unchanged', 'unchanged', 'fold 8', 'unchanged', 'fold 7', 'unchanged', 'unchanged',
  ]);
});

test('countsText names each count that isn\'t zero, in order, in both vocabularies', () => {
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(countsText({ cellsChanged: 2, cellsAdded: 1, cellsRemoved: 0, outputsChanged: 1 }, words), '2 cells changed, 1 cell added, 1 output changed');
    assert.equal(countsText({ cellsChanged: 1, cellsAdded: 0, cellsRemoved: 3, outputsChanged: 2 }, words),
      '1 cell changed, 3 cells removed, 2 outputs changed');
    assert.equal(countsText({ cellsChanged: 0, cellsAdded: 2, cellsRemoved: 1, outputsChanged: 0 }, words), '2 cells added, 1 cell removed');
    assert.equal(countsText({ cellsChanged: 0, cellsAdded: 0, cellsRemoved: 0, outputsChanged: 0 }, words), '');
  }
});

function recordedNotebook() {
  const path = 'analysis/claims.ipynb';
  const { diff: text } = recordedDiff(data, 'Rerun the claims analysis', path, { full: true });
  const patch = findPatch(parsePatch(text), path);
  return { patch, result: notebookDiff(patch) };
}

test('Rerun the claims analysis: cells in the new order, with the added and removed ones', () => {
  const { result } = recordedNotebook();

  assert.deepEqual(result.items.map((item) => [item.kind, (item.cell ?? item.new).id]), [
    ['changed', 'title'], ['changed', 'load'], ['unchanged', 'totals'], ['added', 'regions'], ['changed', 'chart'],
    ['unchanged', 'logo'], ['removed', 'next-steps'], ['changed', 'vets'],
  ]);
  assert.deepEqual(result.items.map((item) => [item.numbers.old, item.numbers.new]), [
    [1, 1], [2, 2], [3, 3], [null, 4], [4, 5], [5, 6], [6, null], [7, 7],
  ]);
  assert.deepEqual(result.counts, { cellsChanged: 4, cellsAdded: 1, cellsRemoved: 1, outputsChanged: 3 });
  assert.deepEqual([result.status, result.metadataOnly, result.language], ['changed', false, 'python']);
});

test('Rerun the claims analysis: the edited Markdown cell\'s prose, and the code cell\'s lines', () => {
  const { items } = recordedNotebook().result;
  const [title, chart] = [items[0], items[4]];
  const changed = title.source.prose.items.find((item) => item.kind === 'changed');
  const text = (runs) => runs.map((run) => run.text).join('');

  assert.deepEqual(title.source.prose.items.map((item) => item.kind), ['unchanged', 'changed']);
  assert.deepEqual(changed.segments.filter((segment) => segment.op !== 'equal').map((segment) => [segment.op, text(segment.runs)]), [
    ['insert', ' and region'],
  ]);
  assert.equal(chart.source.kind, 'lines');
  assert.deepEqual(marked(chart.source.file.hunks[0].lines.filter((line) => line.kind !== ' ')), [
    '-ax = claims.groupby("Species")["Amount"].sum().plot.bar()',
    '+colors = ["#3465a4", "#e67828", "#3ca05a"]',
    '+ax = claims.groupby("Species")["Amount"].sum().plot.bar(color=colors)',
  ]);
});

test('Rerun the claims analysis: the chart\'s image pair, the loaded count\'s stream and the error\'s traceback', () => {
  const { items } = recordedNotebook().result;
  const [load, chart, vets] = [items[1], items[4], items[7]];

  assert.deepEqual(chart.outputs.map((output) => [output.kind, output.old?.type, output.segments]), [['changed', 'image/png', null]]);
  assert.notEqual(chart.outputs[0].old.base64, chart.outputs[0].new.base64);
  assert.equal(load.source, null);
  assert.deepEqual(load.outputs.map((output) => [output.kind, output.old.text, output.new.text]), [['changed', '30 claims\n', '31 claims\n']]);
  assert.deepEqual([vets.source, vets.outputs.map((output) => output.kind)], [null, ['changed']]);
  assert.match(vets.outputs[0].new.traceback, /In\[5\]/);
});

test('Rerun the claims analysis: the cells unchanged despite their run counts, and every cell\'s rows', () => {
  const { patch, result } = recordedNotebook();
  const lines = patch.hunks[0].lines;
  const kinds = (item) => new Set(item.rows.map((row) => lines[row].kind));

  assert.deepEqual(result.items.filter((item) => item.kind === 'unchanged').map((item) => item.outputs.map((output) => output.kind)), [['unchanged'], []]);
  for (const item of result.items) {
    const id = (item.cell ?? item.new).id;
    assert.ok(item.rows.some((row) => lines[row].text.trim() === `"id": "${id}",`), id);
  }
  assert.ok(kinds(result.items[3]).has('+') && !kinds(result.items[3]).has('-'), 'the added cell shares only context lines');
  assert.deepEqual([...kinds(result.items[6])], ['-']);
  assert.ok(kinds(result.items[2]).has('-') && kinds(result.items[2]).has('+'), 'the run count of totals changed');
});

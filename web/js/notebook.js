/** Reads a Jupyter notebook in nbformat 4 into its cells and their shown outputs, each cell with its lines in the file. */

import { parseJsonDocument, SettingsError } from './json-document.js';

/** @typedef {{ kind: 'stream', name: 'stdout'|'stderr', text: string } | { kind: 'image', type: string, base64: string }
             | { kind: 'markdown', text: string } | { kind: 'text', text: string } | { kind: 'error', name: string, value: string, traceback: string }
             | { kind: 'unshown', reason: 'html'|'type', type: string|null }} Output */
/** @typedef {{ id: string|null, type: 'markdown'|'code'|'raw', source: string, count: number|null,
               attachments: Map<string, { type: string, base64: string }>, outputs: Output[], lines: [number, number] }} Cell */
/** @typedef {{ language: string|null, cells: Cell[] }} Notebook */

const CELL_TYPES = new Set(['markdown', 'code', 'raw']);
const STREAMS = new Set(['stdout', 'stderr']);
const SVG = 'image/svg+xml';
const IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/gif', SVG];
const TEXT_TYPES = [['text/markdown', 'markdown'], ['text/plain', 'text'], ['application/json', 'text']];
const HTML = 'text/html';
const ANSI = /\u001b\[[^A-Za-z]*[A-Za-z]/g;
const ATTACHMENT = 'attachment:';
const CHUNK = 0x8000;

/** An error reading a notebook: `reason` is `json` with its `line`, `version`, or `format` with the first `field` not of nbformat 4's shape. */
export class NotebookError extends Error {
  constructor(reason, message, { line = null, field = null } = {}) {
    super(message);
    this.name = 'NotebookError';
    this.reason = reason;
    this.line = line;
    this.field = field;
  }
}

/** Parses a notebook's JSON through `parseJsonDocument`; throws a NotebookError: `json` with its line, `version` for nbformat other than 4, or `format`. */
export function parseNotebook(text) {
  let root;
  try {
    root = parseJsonDocument(text);
  } catch (error) {
    if (!(error instanceof SettingsError)) throw error;
    throw new NotebookError('json', error.message, { line: error.line });
  }
  const version = valueAt(root, 'nbformat');
  if (version?.type !== 'number') throw shapeError('nbformat');
  if (version.value !== 4) throw new NotebookError('version', `a notebook in nbformat 4, not ${version.text}`);
  const cells = valueAt(root, 'cells');
  if (cells?.type !== 'array') throw shapeError('cells');
  return { language: languageOf(valueAt(root, 'metadata')), cells: cells.items.map(cellOf) };
}

/** An output's content as one string, for equality and edit scripts: its kind and text, or its image type and data. */
export function outputKey(output) {
  return JSON.stringify(output);
}

/** The `data:` URL of a Markdown cell's `attachment:<name>` image source, or null when `src` isn't one or the cell has no such attachment. */
export function attachmentUrl(cell, src) {
  if (!src.startsWith(ATTACHMENT)) return null;
  const image = cell.attachments.get(decoded(src.slice(ATTACHMENT.length)));
  return image === undefined ? null : `data:${image.type};base64,${image.base64}`;
}

// a name that isn't valid percent-encoding is looked up as written
function decoded(name) {
  try {
    return decodeURIComponent(name);
  } catch {
    return name;
  }
}

function shapeError(field) {
  return new NotebookError('format', `a notebook whose ${field} field is as nbformat 4 writes it`, { field });
}

function valueAt(node, key) {
  return node?.type === 'object' ? node.entries.find((entry) => entry.key === key)?.value : undefined;
}

function stringAt(node, key) {
  const value = valueAt(node, key);
  return value?.type === 'string' ? value.value : null;
}

function languageOf(metadata) {
  return stringAt(valueAt(metadata, 'language_info'), 'name') ?? stringAt(valueAt(metadata, 'kernelspec'), 'language');
}

function cellOf(node) {
  const type = stringAt(node, 'cell_type');
  if (!CELL_TYPES.has(type)) throw shapeError('cell_type');
  const source = textOf(valueAt(node, 'source'), 'source');
  const count = valueAt(node, 'execution_count');
  const outputs = valueAt(node, 'outputs');
  if (type === 'code' && outputs !== undefined && outputs.type !== 'array') throw shapeError('outputs');
  return {
    id: stringAt(node, 'id'),
    type,
    source,
    count: type === 'code' && count?.type === 'number' ? count.value : null,
    attachments: type === 'markdown' ? attachmentsOf(valueAt(node, 'attachments')) : new Map(),
    outputs: type === 'code' && outputs !== undefined ? outputsOf(outputs.items) : [],
    lines: node.lines,
  };
}

// a string, or a list of strings joined
function textOf(node, field) {
  if (node?.type === 'string') return node.value;
  if (node?.type !== 'array' || node.items.some((item) => item.type !== 'string')) throw shapeError(field);
  return node.items.map((item) => item.value).join('');
}

function outputsOf(nodes) {
  const outputs = [];
  for (const node of nodes) {
    const output = outputOf(node);
    const last = outputs.at(-1);
    if (output.kind === 'stream' && last?.kind === 'stream' && last.name === output.name) last.text += output.text;
    else outputs.push(output);
  }
  return outputs;
}

function outputOf(node) {
  const type = stringAt(node, 'output_type');
  if (type === null) throw shapeError('output_type');
  if (type === 'stream') {
    const name = stringAt(node, 'name');
    if (!STREAMS.has(name)) throw shapeError('name');
    return { kind: 'stream', name, text: textOf(valueAt(node, 'text'), 'text') };
  }
  if (type === 'display_data' || type === 'execute_result') {
    const data = valueAt(node, 'data');
    if (data?.type !== 'object') throw shapeError('data');
    return bundleOutput(data);
  }
  if (type === 'error') {
    const [name, value, traceback] = [stringAt(node, 'ename'), stringAt(node, 'evalue'), valueAt(node, 'traceback')];
    if (name === null) throw shapeError('ename');
    if (value === null) throw shapeError('evalue');
    if (traceback?.type !== 'array' || traceback.items.some((item) => item.type !== 'string')) throw shapeError('traceback');
    return { kind: 'error', name, value, traceback: traceback.items.map((item) => item.value.replace(ANSI, '')).join('\n') };
  }
  return { kind: 'unshown', reason: 'type', type };
}

function bundleOutput(data) {
  const image = imageOf(data);
  if (image !== null) return { kind: 'image', ...image };
  for (const [type, kind] of TEXT_TYPES) {
    const value = valueAt(data, type);
    if (value === undefined) continue;
    const text = type === 'application/json' ? JSON.stringify(plain(value), null, 2) : textOf(value, type);
    return { kind, text };
  }
  if (valueAt(data, HTML) !== undefined) return { kind: 'unshown', reason: 'html', type: HTML };
  return { kind: 'unshown', reason: 'type', type: data.entries[0]?.key ?? null };
}

// the first image type of a MIME bundle, as base64 without whitespace; null when it has none
function imageOf(bundle) {
  for (const type of IMAGE_TYPES) {
    const value = valueAt(bundle, type);
    if (value === undefined) continue;
    const text = textOf(value, type);
    if (type === SVG) return { type, base64: base64Utf8(text) };
    return { type, base64: /\s/.test(text) ? text.replace(/\s+/g, '') : text };
  }
  return null;
}

function attachmentsOf(node) {
  const attachments = new Map();
  if (node === undefined) return attachments;
  if (node.type !== 'object') throw shapeError('attachments');
  for (const { key, value } of node.entries) {
    if (value.type !== 'object') throw shapeError('attachments');
    const image = imageOf(value);
    if (image !== null) attachments.set(key, image);
  }
  return attachments;
}

function base64Utf8(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  for (let at = 0; at < bytes.length; at += CHUNK) binary += String.fromCharCode(...bytes.subarray(at, at + CHUNK));
  return btoa(binary);
}

function plain(node) {
  if (node.type === 'object') return Object.fromEntries(node.entries.map((entry) => [entry.key, plain(entry.value)]));
  if (node.type === 'array') return node.items.map(plain);
  return node.type === 'null' ? null : node.value;
}

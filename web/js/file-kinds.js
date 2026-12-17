/** Kinds of changed files by extension, the switches that show them by their views, and whether a header offers that view. */

import { MODE_NAMES, isActive } from './tools.js';
import { fill } from './words.js';

/** @typedef {'markdown'|'text'|'image'|'svg'|'table'|'spreadsheet'|'settings'|'notebook'|'other'} Kind */

const KINDS = new Map([
  ...['md', 'markdown', 'mdown', 'mkd', 'mkdn'].map((extension) => [extension, 'markdown']),
  ...['txt', 'text'].map((extension) => [extension, 'text']),
  ...['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'tif', 'tiff', 'avif', 'heic', 'heif'].map((extension) => [extension, 'image']),
  ['svg', 'svg'],
  ...['csv', 'tsv', 'tab'].map((extension) => [extension, 'table']),
  ...['xlsx', 'xlsm'].map((extension) => [extension, 'spreadsheet']),
  ...['json', 'jsonc', 'yaml', 'yml'].map((extension) => [extension, 'settings']),
  ['ipynb', 'notebook'],
]);
const TOOLS = { markdown: 'renderedMarkdown', text: 'readingView', image: 'imageCompare', svg: 'svgCompare' };
const TYPES = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  webp: 'image/webp',
  bmp: 'image/bmp',
  ico: 'image/x-icon',
  tif: 'image/tiff',
  tiff: 'image/tiff',
  avif: 'image/avif',
  heic: 'image/heic',
  heif: 'image/heic',
  svg: 'image/svg+xml',
};
const NO_VIEW = new Set(['submodule', 'lfs', 'repository']);
// each kind's chooser labels, without and with its view, and title, by key in the words' views group
const CHOOSERS = {
  markdown: { off: 'lines', on: 'rendered', title: 'markdownTitle' },
  text: { off: 'lines', on: 'reading', title: 'textTitle' },
  image: { off: 'info', on: 'compare', title: 'imageTitle' },
  svg: { off: 'code', on: 'compare', title: 'svgTitle' },
};

/** The kind of a change's file from its path's extension, ignoring case: the new path, or the old one for a deletion. */
export function fileKind(change) {
  return KINDS.get(extension(change.path)) ?? 'other';
}

/** The switch that shows a kind with its view: renderedMarkdown, readingView, imageCompare, svgCompare, or null for a kind without a view. */
export function viewTool(kind) {
  return TOOLS[kind] ?? null;
}

/** The MIME type of an image or SVG path, by extension, or null. */
export function imageType(path) {
  return Object.hasOwn(TYPES, extension(path)) ? TYPES[extension(path)] : null;
}

/** Whether a change's header offers its kind's view, by `classify`'s result: not for other files, submodules, LFS pointers, repositories or binary prose. */
export function offersView(kind, result) {
  if (viewTool(kind) === null || NO_VIEW.has(result.state)) return false;
  return !(result.state === 'binary' && (kind === 'markdown' || kind === 'text'));
}

/** The header's chooser for a change in the window's tools: its switch, two options with labels, the chosen one and a title; null when it doesn't show. */
export function chooserState(change, result, tools, words) {
  const kind = fileKind(change);
  if (!offersView(kind, result)) return null;
  const tool = viewTool(kind);
  const { off, on, title } = CHOOSERS[kind];
  return {
    tool,
    on: isActive(tools, tool),
    options: [
      { on: false, label: words.views[off] },
      { on: true, label: words.views[on] },
    ],
    title: fill(words.views[title], { mode: MODE_NAMES[tools.mode] }),
  };
}

function extension(path) {
  const name = path.slice(path.lastIndexOf('/') + 1);
  const dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.slice(dot + 1).toLowerCase();
}

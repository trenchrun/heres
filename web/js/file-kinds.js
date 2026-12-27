/** Kinds of changed files by path, the switches that show them by their views, and whether a header offers that view. */

import { languageOf } from './shown-text.js';
import { MODE_NAMES, isActive } from './tools.js';
import { translationFormat } from './translations.js';
import { fill } from './words.js';

/**
 * @typedef {'markdown'|'text'|'image'|'svg'|'table'|'spreadsheet'|'settings'|'notebook'|'word'|'pdf'|'slides'|'code'|'translations'
 *   |'richText'|'document'|'deck'|'sheet'|'artwork'|'video'|'sound'|'model'|'font'|'other'} Kind
 */

const KINDS = new Map([
  ...['md', 'markdown', 'mdown', 'mkd', 'mkdn'].map((extension) => [extension, 'markdown']),
  ...['txt', 'text'].map((extension) => [extension, 'text']),
  ...['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'tif', 'tiff', 'avif', 'heic', 'heif'].map((extension) => [extension, 'image']),
  ['svg', 'svg'],
  ...['csv', 'tsv', 'tab'].map((extension) => [extension, 'table']),
  ...['xlsx', 'xlsm'].map((extension) => [extension, 'spreadsheet']),
  ...['json', 'jsonc', 'yaml', 'yml'].map((extension) => [extension, 'settings']),
  ['ipynb', 'notebook'],
  ...['docx', 'docm'].map((extension) => [extension, 'word']),
  ['pdf', 'pdf'],
  ...['pptx', 'pptm'].map((extension) => [extension, 'slides']),
  ['rtf', 'richText'],
  ...['doc', 'odt', 'pages'].map((extension) => [extension, 'document']),
  ...['ppt', 'pps', 'odp', 'key'].map((extension) => [extension, 'deck']),
  ...['xls', 'ods', 'numbers'].map((extension) => [extension, 'sheet']),
  ...[
    'psd', 'psb', 'ai', 'sketch', 'afdesign', 'afphoto', 'afpub', 'exr', 'hdr', 'tga', 'jp2', 'icns', 'dng', 'cr2', 'cr3', 'nef', 'arw', 'raf',
    'orf', 'rw2',
  ].map((extension) => [extension, 'artwork']),
  ...['mov', 'mp4', 'm4v'].map((extension) => [extension, 'video']),
  ...['mp3', 'm4a', 'aac', 'wav', 'aif', 'aiff', 'caf', 'flac'].map((extension) => [extension, 'sound']),
  ...['usdz', 'usdc', 'usd', 'obj', 'stl', 'ply', 'blend'].map((extension) => [extension, 'model']),
  ...['ttf', 'otf', 'ttc'].map((extension) => [extension, 'font']),
]);
const TOOLS = {
  markdown: 'renderedMarkdown',
  text: 'readingView',
  image: 'imageCompare',
  svg: 'svgCompare',
  table: 'tableView',
  spreadsheet: 'spreadsheetView',
  settings: 'settingsView',
  notebook: 'notebookView',
  word: 'wordView',
  pdf: 'pdfView',
  slides: 'slidesView',
  code: 'shownText',
  translations: 'translationsView',
  richText: 'quickLook',
  document: 'quickLook',
  deck: 'quickLook',
  sheet: 'quickLook',
  artwork: 'quickLook',
  video: 'quickLook',
  sound: 'quickLook',
  model: 'quickLook',
  font: 'quickLook',
};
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
// the kinds whose views read text, which a file git reads as binary doesn't offer, and those whose views read binary files only
const TEXT_KINDS = new Set(['markdown', 'text', 'table', 'settings', 'notebook', 'code', 'translations']);
const BINARY_KINDS = new Set(['spreadsheet', 'word', 'pdf', 'slides', 'document', 'deck', 'sheet', 'artwork', 'video', 'sound', 'font']);
// the kinds with views of their own that offer Quick Look too, since those don't show how a page or slide looks
const OFFICE_KINDS = new Set(['spreadsheet', 'word', 'slides']);
const PREVIEW_CHOOSER = { off: 'info', offText: 'lines', on: 'preview', title: 'previewTitle' };
// each kind's chooser labels, without and with its view, and title, by key in the words' views group; `offText` replaces `off` for a file git
// reads as text
const CHOOSERS = {
  markdown: { off: 'lines', on: 'rendered', title: 'markdownTitle' },
  text: { off: 'lines', on: 'reading', title: 'textTitle' },
  image: { off: 'info', on: 'compare', title: 'imageTitle' },
  svg: { off: 'code', on: 'compare', title: 'svgTitle' },
  table: { off: 'lines', on: 'table', title: 'tableTitle' },
  spreadsheet: { off: 'info', on: 'table', title: 'spreadsheetTitle' },
  settings: { off: 'lines', on: 'settings', title: 'settingsTitle' },
  notebook: { off: 'lines', on: 'notebook', title: 'notebookTitle' },
  word: { off: 'info', on: 'document', title: 'wordTitle' },
  pdf: { off: 'info', on: 'pages', title: 'pdfTitle' },
  slides: { off: 'info', on: 'slides', title: 'slidesTitle' },
  code: { off: 'code', on: 'text', title: 'codeTitle' },
  translations: { off: 'lines', on: 'text', title: 'translationsTitle' },
  richText: PREVIEW_CHOOSER,
  document: PREVIEW_CHOOSER,
  deck: PREVIEW_CHOOSER,
  sheet: PREVIEW_CHOOSER,
  artwork: PREVIEW_CHOOSER,
  video: PREVIEW_CHOOSER,
  sound: PREVIEW_CHOOSER,
  model: PREVIEW_CHOOSER,
  font: PREVIEW_CHOOSER,
};

/** The kind of a change's file from its path, the new one or the old one for a deletion: code, translations, else by extension ignoring case. */
export function fileKind(change) {
  if (languageOf(change.path) !== null) return 'code';
  if (translationFormat(change.path) !== null) return 'translations';
  return KINDS.get(extension(change.path)) ?? 'other';
}

/** The switch that shows a kind with its view, such as renderedMarkdown or tableView, or null for a kind without a view. */
export function viewTool(kind) {
  return TOOLS[kind] ?? null;
}

/** The MIME type of an image or SVG path, by extension, or null. */
export function imageType(path) {
  return Object.hasOwn(TYPES, extension(path)) ? TYPES[extension(path)] : null;
}

/** Whether a header offers a kind's view by `classify`'s result: not for submodules, LFS pointers, repositories or binary text; some kinds only as binary. */
export function offersView(kind, result) {
  if (viewTool(kind) === null || NO_VIEW.has(result.state)) return false;
  if (BINARY_KINDS.has(kind)) return result.state === 'binary';
  return !(result.state === 'binary' && TEXT_KINDS.has(kind));
}

/** The header's chooser for a change in the window's tools: its switch, two options with labels, the chosen one and a title; null when it doesn't show. */
export function chooserState(change, result, tools, words) {
  const kind = fileKind(change);
  if (!offersView(kind, result)) return null;
  const tool = viewTool(kind);
  const { off, offText = off, on, title } = CHOOSERS[kind];
  return {
    tool,
    on: isActive(tools, tool),
    options: [
      { on: false, label: words.views[result.state === 'binary' ? off : offText] },
      { on: true, label: words.views[on] },
    ],
    title: fill(words.views[title], { mode: MODE_NAMES[tools.mode] }),
  };
}

/** Whether a file's header offers Quick Look, by `classify`'s result, in the window's tools. */
export function offersQuickLook(change, result, tools) {
  const kind = fileKind(change);
  if (!isActive(tools, 'quickLook')) return false;
  return (OFFICE_KINDS.has(kind) || viewTool(kind) === 'quickLook') && offersView(kind, result);
}

function extension(path) {
  const name = path.slice(path.lastIndexOf('/') + 1);
  const dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.slice(dot + 1).toLowerCase();
}

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fileKind, imageType, offersView, viewTool } from '../js/file-kinds.js';

const change = (path, fields = {}) => ({ status: 'M', path, oldPath: null, ...fields });

test('each extension gives its kind, ignoring case', () => {
  const kinds = {
    markdown: ['md', 'markdown', 'mdown', 'mkd', 'mkdn', 'MD', 'Markdown'],
    text: ['txt', 'text', 'TXT'],
    image: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'tif', 'tiff', 'avif', 'heic', 'heif', 'PNG', 'JpEg'],
    svg: ['svg', 'SVG'],
  };
  for (const [kind, extensions] of Object.entries(kinds)) {
    for (const extension of extensions) assert.equal(fileKind(change(`docs/file.${extension}`)), kind, extension);
  }
});

test('other extensions, no extension and dotfiles are other', () => {
  for (const path of ['build.js', 'fonts/serif.woff2', 'README', '.md', 'notes.md.orig', 'docs.md/file']) {
    assert.equal(fileKind(change(path)), 'other', path);
  }
});

test('a deletion takes its kind from its old path, and a rename from its new path', () => {
  assert.equal(fileKind(change('images/sketch.jpg', { status: 'D' })), 'image');
  assert.equal(fileKind(change('notes.txt', { status: 'R', oldPath: 'notes.md' })), 'text');
});

test('each kind has its view\'s switch, and other has none', () => {
  assert.equal(viewTool('markdown'), 'renderedMarkdown');
  assert.equal(viewTool('text'), 'readingView');
  assert.equal(viewTool('image'), 'imageCompare');
  assert.equal(viewTool('svg'), 'svgCompare');
  assert.equal(viewTool('other'), null);
});

test('each image extension has its MIME type, ignoring case, and other paths none', () => {
  const types = {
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
    SVG: 'image/svg+xml',
  };
  for (const [extension, type] of Object.entries(types)) assert.equal(imageType(`images/a.${extension}`), type, extension);
  for (const path of ['chapter.md', 'notes.txt', 'image', 'a.woff2']) assert.equal(imageType(path), null, path);
});

test('a header offers its kind\'s view for every diff state but submodules, LFS pointers and repositories', () => {
  const offered = ['text', 'large', 'empty', 'modeOnly', 'unchangedRename'];
  for (const kind of ['markdown', 'text', 'image', 'svg']) {
    for (const state of offered) assert.equal(offersView(kind, { state }), true, `${kind} ${state}`);
    for (const state of ['submodule', 'lfs', 'repository']) assert.equal(offersView(kind, { state }), false, `${kind} ${state}`);
  }
});

test('a binary image or SVG offers its view, and binary Markdown or text doesn\'t', () => {
  assert.equal(offersView('image', { state: 'binary' }), true);
  assert.equal(offersView('svg', { state: 'binary' }), true);
  assert.equal(offersView('markdown', { state: 'binary' }), false);
  assert.equal(offersView('text', { state: 'binary' }), false);
});

test('other files never offer a view', () => {
  for (const state of ['text', 'binary', 'large', 'empty']) assert.equal(offersView('other', { state }), false, state);
});

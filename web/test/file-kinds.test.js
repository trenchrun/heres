import { test } from 'node:test';
import assert from 'node:assert/strict';
import { chooserState, fileKind, imageType, offersQuickLook, offersView, viewTool } from '../js/file-kinds.js';
import { WORDS } from '../js/words.js';

const change = (path, fields = {}) => ({ status: 'M', path, oldPath: null, ...fields });
const tools = (mode, on = []) => ({ mode, own: false, choices: {}, on: new Set(on), error: null });
const TEXT = { state: 'text' };

test('each extension gives its kind, ignoring case', () => {
  const kinds = {
    markdown: ['md', 'markdown', 'mdown', 'mkd', 'mkdn', 'MD', 'Markdown'],
    text: ['txt', 'text', 'TXT'],
    image: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'ico', 'tif', 'tiff', 'avif', 'heic', 'heif', 'PNG', 'JpEg'],
    svg: ['svg', 'SVG'],
    table: ['csv', 'tsv', 'tab', 'CSV', 'Tsv'],
    spreadsheet: ['xlsx', 'xlsm', 'XLSX'],
    settings: ['json', 'jsonc', 'yaml', 'yml', 'JSON', 'YmL'],
    notebook: ['ipynb', 'IPYNB'],
    word: ['docx', 'docm', 'DOCX', 'DocM'],
    pdf: ['pdf', 'PDF', 'Pdf'],
    slides: ['pptx', 'pptm', 'PPTX', 'pPtM'],
    richText: ['rtf', 'RTF'],
    document: ['doc', 'odt', 'pages', 'DOC', 'Pages'],
    deck: ['ppt', 'pps', 'odp', 'key', 'PPT', 'Key'],
    sheet: ['xls', 'ods', 'numbers', 'XLS', 'Numbers'],
    artwork: [
      'psd', 'psb', 'ai', 'sketch', 'afdesign', 'afphoto', 'afpub', 'exr', 'hdr', 'tga', 'jp2', 'icns', 'dng', 'cr2', 'cr3', 'nef', 'arw', 'raf',
      'orf', 'rw2', 'PSD', 'CR2',
    ],
    video: ['mov', 'mp4', 'm4v', 'MOV', 'Mp4'],
    sound: ['mp3', 'm4a', 'aac', 'wav', 'aif', 'aiff', 'caf', 'flac', 'MP3', 'Wav'],
    model: ['usdz', 'usdc', 'usd', 'obj', 'stl', 'ply', 'blend', 'USDZ', 'Stl'],
    font: ['ttf', 'otf', 'ttc', 'TTF', 'Otf'],
  };
  for (const [kind, extensions] of Object.entries(kinds)) {
    for (const extension of extensions) assert.equal(fileKind(change(`docs/file.${extension}`)), kind, extension);
  }
});

test('other extensions, no extension and dotfiles are other', () => {
  for (const path of ['build.sh', 'fonts/serif.woff2', 'README', '.md', 'notes.md.orig', 'docs.md/file']) {
    assert.equal(fileKind(change(path)), 'other', path);
  }
});

test('each code extension gives the code kind, ignoring case', () => {
  for (const extension of ['js', 'mjs', 'cjs', 'jsx', 'ts', 'mts', 'cts', 'tsx', 'py', 'swift', 'kt', 'kts', 'JS', 'Swift', 'KT']) {
    assert.equal(fileKind(change(`app/file.${extension}`)), 'code', extension);
  }
});

test('Apple strings files, String Catalogs and Android string resources give the translations kind', () => {
  for (const path of ['ios/de.lproj/Localizable.strings', 'ios/Localizable.xcstrings', 'android/app/src/main/res/values/strings.xml',
    'android/app/src/main/res/values-de/strings.xml']) {
    assert.equal(fileKind(change(path)), 'translations', path);
  }
});

test('an Android resource file other than strings.xml, or strings.xml outside a values folder in res, is other', () => {
  for (const path of ['android/app/src/main/res/values/colors.xml', 'android/strings.xml', 'android/app/src/main/values/strings.xml']) {
    assert.equal(fileKind(change(path)), 'other', path);
  }
});

test('a deletion takes its kind from its old path, and a rename from its new path', () => {
  assert.equal(fileKind(change('ios/RenewalView.swift', { status: 'D' })), 'code');
  assert.equal(fileKind(change('android/res/values-de/strings.xml', { status: 'D' })), 'translations');
  assert.equal(fileKind(change('docs/renewal.md', { status: 'R', oldPath: 'ios/Renewal.swift' })), 'markdown');
  assert.equal(fileKind(change('images/sketch.jpg', { status: 'D' })), 'image');
  assert.equal(fileKind(change('notes.txt', { status: 'R', oldPath: 'notes.md' })), 'text');
  assert.equal(fileKind(change('data/claims.csv', { status: 'D' })), 'table');
  assert.equal(fileKind(change('site/prices.yaml', { status: 'R', oldPath: 'site/prices.json' })), 'settings');
  assert.equal(fileKind(change('policy/wording.docx', { status: 'D' })), 'word');
  assert.equal(fileKind(change('marketing/brochure.pdf', { status: 'D' })), 'pdf');
  assert.equal(fileKind(change('sales/pitch.pptx', { status: 'D' })), 'slides');
});

test('each kind has its view\'s switch, and other has none', () => {
  assert.equal(viewTool('markdown'), 'renderedMarkdown');
  assert.equal(viewTool('text'), 'readingView');
  assert.equal(viewTool('image'), 'imageCompare');
  assert.equal(viewTool('svg'), 'svgCompare');
  assert.equal(viewTool('table'), 'tableView');
  assert.equal(viewTool('spreadsheet'), 'spreadsheetView');
  assert.equal(viewTool('settings'), 'settingsView');
  assert.equal(viewTool('notebook'), 'notebookView');
  assert.equal(viewTool('other'), null);
});

test('a Word document\'s switch is wordView', () => {
  assert.equal(viewTool('word'), 'wordView');
});

test('a slide deck\'s switch is slidesView', () => {
  assert.equal(viewTool('slides'), 'slidesView');
});

test('a code file\'s switch is shownText, and a translation file\'s translationsView', () => {
  assert.equal(viewTool('code'), 'shownText');
  assert.equal(viewTool('translations'), 'translationsView');
});

test('a PDF\'s switch is pdfView', () => {
  assert.equal(viewTool('pdf'), 'pdfView');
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

test('a binary image or SVG offers its view, and binary Markdown, text or a binary table doesn\'t', () => {
  assert.equal(offersView('image', { state: 'binary' }), true);
  assert.equal(offersView('svg', { state: 'binary' }), true);
  assert.equal(offersView('markdown', { state: 'binary' }), false);
  assert.equal(offersView('text', { state: 'binary' }), false);
  assert.equal(offersView('table', { state: 'binary' }), false);
});

test('a table offers its view as text does, but not as a Git LFS pointer, a submodule or a repository', () => {
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename']) assert.equal(offersView('table', { state }), true, state);
  for (const state of ['submodule', 'lfs', 'repository']) assert.equal(offersView('table', { state }), false, state);
});

test('a spreadsheet offers its view only while git reads it as binary', () => {
  assert.equal(offersView('spreadsheet', { state: 'binary' }), true);
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename', 'submodule', 'lfs', 'repository']) {
    assert.equal(offersView('spreadsheet', { state }), false, state);
  }
});

test('other files never offer a view', () => {
  for (const state of ['text', 'binary', 'large', 'empty']) assert.equal(offersView('other', { state }), false, state);
});

const STATES = ['text', 'large', 'empty', 'modeOnly', 'unchangedRename'];
const PREVIEWED = ['old.doc', 'talk.key', 'budget.xls', 'art/badge.psd', 'ad.mp4', 'sound/jingle.wav', 'fonts/serif.ttf'];

test('each kind macOS previews has the quickLook switch', () => {
  for (const kind of ['richText', 'document', 'deck', 'sheet', 'artwork', 'video', 'sound', 'model', 'font']) {
    assert.equal(viewTool(kind), 'quickLook', kind);
  }
});

test('rich text and 3D models offer their view as binary or text, but not as a Git LFS pointer, a submodule or a repository', () => {
  for (const kind of ['richText', 'model']) {
    for (const state of [...STATES, 'binary']) assert.equal(offersView(kind, { state }), true, `${kind} ${state}`);
    for (const state of ['submodule', 'lfs', 'repository']) assert.equal(offersView(kind, { state }), false, `${kind} ${state}`);
  }
});

test('the other kinds macOS previews offer their view only while git reads them as binary', () => {
  for (const kind of ['document', 'deck', 'sheet', 'artwork', 'video', 'sound', 'font']) {
    assert.equal(offersView(kind, { state: 'binary' }), true, kind);
    for (const state of [...STATES, 'submodule', 'lfs', 'repository']) assert.equal(offersView(kind, { state }), false, `${kind} ${state}`);
  }
});

test('a binary file macOS previews has a chooser of Info or Details, and Preview', () => {
  for (const path of [...PREVIEWED, 'launch/brief.rtf', 'print/tag.stl']) {
    assert.deepEqual(chooserState(change(path), { state: 'binary' }, tools('engineering'), WORDS.gitTerms), {
      tool: 'quickLook',
      on: false,
      options: [
        { on: false, label: 'Info' },
        { on: true, label: 'Preview' },
      ],
      title: 'Files macOS can preview show this way in Engineering mode.',
    }, path);
  }
  assert.deepEqual(chooserState(change('art/badge.psd'), { state: 'binary' }, tools('product', ['quickLook']), WORDS.plainWords), {
    tool: 'quickLook',
    on: true,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Preview' },
    ],
    title: 'Files macOS can preview show this way in Product mode.',
  });
});

test('rich text or a 3D model git reads as text has a chooser of Diff or Lines, and Preview', () => {
  const labels = (path, state, words) => chooserState(change(path), { state }, tools('product'), words).options.map((option) => option.label);
  for (const path of ['launch/brief.rtf', 'print/tag.obj']) {
    for (const state of STATES) {
      assert.deepEqual(labels(path, state, WORDS.gitTerms), ['Diff', 'Preview'], `${path} ${state}`);
      assert.deepEqual(labels(path, state, WORDS.plainWords), ['Lines', 'Preview'], `${path} ${state}`);
    }
  }
});

test('a private key in a text .key file has no chooser', () => {
  const on = tools('product', ['quickLook']);
  for (const state of ['text', 'large']) assert.equal(chooserState(change('certs/server.key'), { state }, on, WORDS.gitTerms), null, state);
});

test('the chooser doesn\'t show for a submodule, a Git LFS pointer or a repository named as a file macOS previews', () => {
  const on = tools('product', ['quickLook']);
  for (const path of [...PREVIEWED, 'launch/brief.rtf', 'print/tag.stl']) {
    for (const state of ['submodule', 'lfs', 'repository']) assert.equal(chooserState(change(path), { state }, on, WORDS.gitTerms), null, `${path} ${state}`);
  }
});

const OFFICE = [['policy/wording.docx', 'wordView'], ['sales/pitch.pptx', 'slidesView'], ['reports/budget.xlsx', 'spreadsheetView']];

test('every file macOS previews offers Quick Look in either mode while the tool is on, and none while it\'s off', () => {
  for (const path of [...PREVIEWED, 'launch/brief.rtf', 'print/tag.stl']) {
    for (const mode of ['engineering', 'product']) {
      assert.equal(offersQuickLook(change(path), { state: 'binary' }, tools(mode, ['quickLook'])), true, `${path} ${mode}`);
      assert.equal(offersQuickLook(change(path), { state: 'binary' }, tools(mode)), false, `${path} ${mode}`);
    }
  }
});

test('Word documents, decks and workbooks offer Quick Look while the tool is on, with their own view on or off', () => {
  for (const [path, view] of OFFICE) {
    for (const on of [['quickLook'], ['quickLook', view]]) assert.equal(offersQuickLook(change(path), { state: 'binary' }, tools('product', on)), true, path);
    assert.equal(offersQuickLook(change(path), { state: 'binary' }, tools('product', [view])), false, path);
  }
});

test('rich text and 3D models git reads as text offer Quick Look, and a private key in a text .key file or a text .docx doesn\'t', () => {
  const on = tools('product', ['quickLook', 'wordView']);
  for (const state of STATES) {
    for (const path of ['launch/brief.rtf', 'print/tag.obj']) assert.equal(offersQuickLook(change(path), { state }, on), true, `${path} ${state}`);
    for (const path of ['certs/server.key', 'policy/wording.docx']) assert.equal(offersQuickLook(change(path), { state }, on), false, `${path} ${state}`);
  }
});

test('added and removed files offer Quick Look', () => {
  for (const status of ['A', 'D']) {
    assert.equal(offersQuickLook(change('art/badge.psd', { status }), { state: 'binary' }, tools('product', ['quickLook'])), true, status);
  }
});

test('submodules, Git LFS pointers, repositories and files with views that show them as they look don\'t offer Quick Look', () => {
  const on = tools('product', ['quickLook', 'wordView', 'slidesView', 'spreadsheetView', 'pdfView', 'imageCompare', 'notebookView']);
  for (const path of [...PREVIEWED, 'launch/brief.rtf', 'print/tag.stl', ...OFFICE.map(([office]) => office)]) {
    for (const state of ['submodule', 'lfs', 'repository']) assert.equal(offersQuickLook(change(path), { state }, on), false, `${path} ${state}`);
  }
  for (const path of ['marketing/brochure.pdf', 'images/cover.png', 'model.ipynb', 'archive.zip']) {
    for (const state of ['binary', 'text']) assert.equal(offersQuickLook(change(path), { state }, on), false, `${path} ${state}`);
  }
});

test('a Markdown file\'s chooser offers Diff and Rendered in git terms, its switch on or off', () => {
  const options = [
    { on: false, label: 'Diff' },
    { on: true, label: 'Rendered' },
  ];
  const title = 'Markdown files show this way in Engineering mode.';

  assert.deepEqual(chooserState(change('a.md'), TEXT, tools('engineering'), WORDS.gitTerms), { tool: 'renderedMarkdown', on: false, options, title });
  assert.deepEqual(chooserState(change('a.md'), TEXT, tools('engineering', ['renderedMarkdown']), WORDS.gitTerms), {
    tool: 'renderedMarkdown',
    on: true,
    options,
    title,
  });
});

test('a Markdown file\'s chooser offers Lines and Formatted in plain words, naming the window\'s mode', () => {
  assert.deepEqual(chooserState(change('a.md'), TEXT, tools('product', ['renderedMarkdown']), WORDS.plainWords), {
    tool: 'renderedMarkdown',
    on: true,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Formatted' },
    ],
    title: 'Markdown files show this way in Product mode.',
  });
});

test('a text file\'s chooser offers Diff or Lines, and Reading', () => {
  assert.deepEqual(chooserState(change('notes.txt'), TEXT, tools('product'), WORDS.gitTerms), {
    tool: 'readingView',
    on: false,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Reading' },
    ],
    title: 'Text files show this way in Product mode.',
  });
  assert.deepEqual(chooserState(change('notes.txt'), TEXT, tools('engineering', ['readingView']), WORDS.plainWords), {
    tool: 'readingView',
    on: true,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Reading' },
    ],
    title: 'Text files show this way in Engineering mode.',
  });
});

test('a deleted Markdown file and a large one have the chooser', () => {
  assert.equal(chooserState(change('old.md', { status: 'D' }), TEXT, tools('engineering'), WORDS.gitTerms)?.tool, 'renderedMarkdown');
  assert.equal(chooserState(change('big.txt'), { state: 'large' }, tools('engineering'), WORDS.gitTerms)?.tool, 'readingView');
});

test('the chooser doesn\'t show for other files, binary prose, submodules, LFS pointers or repositories', () => {
  const on = tools('product', ['renderedMarkdown', 'readingView', 'imageCompare', 'svgCompare']);
  assert.equal(chooserState(change('build.sh'), TEXT, on, WORDS.gitTerms), null);
  for (const state of ['binary', 'submodule', 'lfs', 'repository']) {
    assert.equal(chooserState(change('a.md'), { state }, on, WORDS.gitTerms), null, `markdown ${state}`);
    assert.equal(chooserState(change('a.txt'), { state }, on, WORDS.gitTerms), null, `text ${state}`);
  }
});

test('an image\'s chooser offers Info and Compare in git terms, and Details and Compare in plain words', () => {
  const binary = { state: 'binary' };
  assert.deepEqual(chooserState(change('images/cover.png'), binary, tools('engineering'), WORDS.gitTerms), {
    tool: 'imageCompare',
    on: false,
    options: [
      { on: false, label: 'Info' },
      { on: true, label: 'Compare' },
    ],
    title: 'Images show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('images/sketch.jpg', { status: 'D' }), binary, tools('product', ['imageCompare']), WORDS.plainWords), {
    tool: 'imageCompare',
    on: true,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Compare' },
    ],
    title: 'Images show this way in Product mode.',
  });
});

test('an SVG\'s chooser offers Diff and Compare in git terms, and Code and Compare in plain words', () => {
  assert.deepEqual(chooserState(change('images/map.svg'), TEXT, tools('engineering', ['svgCompare']), WORDS.gitTerms), {
    tool: 'svgCompare',
    on: true,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Compare' },
    ],
    title: 'SVG files show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('images/map.svg'), { state: 'large' }, tools('product'), WORDS.plainWords), {
    tool: 'svgCompare',
    on: false,
    options: [
      { on: false, label: 'Code' },
      { on: true, label: 'Compare' },
    ],
    title: 'SVG files show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for an image or SVG that is a Git LFS pointer, a submodule or a repository', () => {
  const on = tools('product', ['imageCompare', 'svgCompare']);
  for (const state of ['submodule', 'lfs', 'repository']) {
    assert.equal(chooserState(change('cover.png'), { state }, on, WORDS.gitTerms), null, `image ${state}`);
    assert.equal(chooserState(change('map.svg'), { state }, on, WORDS.gitTerms), null, `svg ${state}`);
  }
});

test('a CSV or TSV file\'s chooser offers Diff or Lines, and Table', () => {
  assert.deepEqual(chooserState(change('data/claims.csv'), TEXT, tools('engineering'), WORDS.gitTerms), {
    tool: 'tableView',
    on: false,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Table' },
    ],
    title: 'CSV and TSV files show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('data/breeds.tsv'), TEXT, tools('product', ['tableView']), WORDS.plainWords), {
    tool: 'tableView',
    on: true,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Table' },
    ],
    title: 'CSV and TSV files show this way in Product mode.',
  });
});

test('a workbook\'s chooser offers Info or Details, and Table', () => {
  const binary = { state: 'binary' };
  assert.deepEqual(chooserState(change('reports/budget.xlsx'), binary, tools('engineering', ['spreadsheetView']), WORDS.gitTerms), {
    tool: 'spreadsheetView',
    on: true,
    options: [
      { on: false, label: 'Info' },
      { on: true, label: 'Table' },
    ],
    title: 'Excel workbooks show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('reports/budget.xlsm', { status: 'A' }), binary, tools('product'), WORDS.plainWords), {
    tool: 'spreadsheetView',
    on: false,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Table' },
    ],
    title: 'Excel workbooks show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a binary or LFS table, or a workbook git reads as text', () => {
  const on = tools('product', ['tableView', 'spreadsheetView']);
  for (const state of ['binary', 'lfs']) assert.equal(chooserState(change('data/claims.csv'), { state }, on, WORDS.gitTerms), null, state);
  for (const state of ['text', 'lfs']) assert.equal(chooserState(change('reports/budget.xlsx'), { state }, on, WORDS.gitTerms), null, state);
});

test('a settings file offers its view as text does, but not as binary, a Git LFS pointer, a submodule or a repository', () => {
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename']) assert.equal(offersView('settings', { state }), true, state);
  for (const state of ['binary', 'submodule', 'lfs', 'repository']) assert.equal(offersView('settings', { state }), false, state);
});

test('a JSON or YAML file\'s chooser offers Diff or Lines, and Settings', () => {
  assert.deepEqual(chooserState(change('site/prices.json'), TEXT, tools('engineering', ['settingsView']), WORDS.gitTerms), {
    tool: 'settingsView',
    on: true,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Settings' },
    ],
    title: 'JSON and YAML files show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('config/site.yaml'), { state: 'large' }, tools('product'), WORDS.plainWords), {
    tool: 'settingsView',
    on: false,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Settings' },
    ],
    title: 'JSON and YAML files show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a binary or LFS settings file', () => {
  const on = tools('product', ['settingsView']);
  for (const state of ['binary', 'lfs']) assert.equal(chooserState(change('site/prices.json'), { state }, on, WORDS.gitTerms), null, state);
});

test('a notebook offers its view as text does, but not as binary, a Git LFS pointer, a submodule or a repository', () => {
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename']) assert.equal(offersView('notebook', { state }), true, state);
  for (const state of ['binary', 'submodule', 'lfs', 'repository']) assert.equal(offersView('notebook', { state }), false, state);
});

test('a notebook\'s chooser offers Diff or Lines, and Notebook', () => {
  assert.deepEqual(chooserState(change('analysis/claims.ipynb'), TEXT, tools('engineering', ['notebookView']), WORDS.gitTerms), {
    tool: 'notebookView',
    on: true,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Notebook' },
    ],
    title: 'Jupyter notebooks show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('analysis/claims.ipynb'), { state: 'large' }, tools('product'), WORDS.plainWords), {
    tool: 'notebookView',
    on: false,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Notebook' },
    ],
    title: 'Jupyter notebooks show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a binary or LFS notebook', () => {
  const on = tools('product', ['notebookView']);
  for (const state of ['binary', 'lfs']) assert.equal(chooserState(change('analysis/claims.ipynb'), { state }, on, WORDS.gitTerms), null, state);
});

test('a Word document offers its view only while git reads it as binary', () => {
  assert.equal(offersView('word', { state: 'binary' }), true);
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename', 'submodule', 'lfs', 'repository']) {
    assert.equal(offersView('word', { state }), false, state);
  }
});

test('a Word document\'s chooser offers Info or Details, and Document', () => {
  const binary = { state: 'binary' };
  assert.deepEqual(chooserState(change('policy/wording.docx'), binary, tools('engineering'), WORDS.gitTerms), {
    tool: 'wordView',
    on: false,
    options: [
      { on: false, label: 'Info' },
      { on: true, label: 'Document' },
    ],
    title: 'Word documents show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('policy/macros.docm', { status: 'D' }), binary, tools('product', ['wordView']), WORDS.plainWords), {
    tool: 'wordView',
    on: true,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Document' },
    ],
    title: 'Word documents show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a Word document git reads as text or a Git LFS pointer', () => {
  const on = tools('product', ['wordView']);
  for (const state of ['text', 'lfs']) assert.equal(chooserState(change('policy/wording.docx'), { state }, on, WORDS.gitTerms), null, state);
});

test('a slide deck offers its view only while git reads it as binary', () => {
  assert.equal(offersView('slides', { state: 'binary' }), true);
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename', 'submodule', 'lfs', 'repository']) {
    assert.equal(offersView('slides', { state }), false, state);
  }
});

test('a slide deck\'s chooser offers Info or Details, and Slides', () => {
  const binary = { state: 'binary' };
  assert.deepEqual(chooserState(change('sales/pitch.pptx'), binary, tools('engineering'), WORDS.gitTerms), {
    tool: 'slidesView',
    on: false,
    options: [
      { on: false, label: 'Info' },
      { on: true, label: 'Slides' },
    ],
    title: 'PowerPoint decks show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('sales/macros.pptm', { status: 'D' }), binary, tools('product', ['slidesView']), WORDS.plainWords), {
    tool: 'slidesView',
    on: true,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Slides' },
    ],
    title: 'PowerPoint decks show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a slide deck git reads as text or a Git LFS pointer', () => {
  const on = tools('product', ['slidesView']);
  for (const state of ['text', 'lfs']) assert.equal(chooserState(change('sales/pitch.pptx'), { state }, on, WORDS.gitTerms), null, state);
});

test('a PDF offers its view only while git reads it as binary', () => {
  assert.equal(offersView('pdf', { state: 'binary' }), true);
  for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename', 'submodule', 'lfs', 'repository']) {
    assert.equal(offersView('pdf', { state }), false, state);
  }
});

test('a PDF\'s chooser offers Info or Details, and Pages', () => {
  const binary = { state: 'binary' };
  assert.deepEqual(chooserState(change('marketing/brochure.pdf'), binary, tools('engineering'), WORDS.gitTerms), {
    tool: 'pdfView',
    on: false,
    options: [
      { on: false, label: 'Info' },
      { on: true, label: 'Pages' },
    ],
    title: 'PDFs show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('marketing/BROCHURE.PDF', { status: 'D' }), binary, tools('product', ['pdfView']), WORDS.plainWords), {
    tool: 'pdfView',
    on: true,
    options: [
      { on: false, label: 'Details' },
      { on: true, label: 'Pages' },
    ],
    title: 'PDFs show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a PDF git reads as text or a Git LFS pointer', () => {
  const on = tools('product', ['pdfView']);
  for (const state of ['text', 'large', 'lfs']) assert.equal(chooserState(change('marketing/brochure.pdf'), { state }, on, WORDS.gitTerms), null, state);
});

test('code and translation files offer their views as text does, but not as binary, a Git LFS pointer, a submodule or a repository', () => {
  for (const kind of ['code', 'translations']) {
    for (const state of ['text', 'large', 'empty', 'modeOnly', 'unchangedRename']) assert.equal(offersView(kind, { state }), true, `${kind} ${state}`);
    for (const state of ['binary', 'submodule', 'lfs', 'repository']) assert.equal(offersView(kind, { state }), false, `${kind} ${state}`);
  }
});

test('a code file\'s chooser offers Diff and Text in git terms, and Code and Text in plain words', () => {
  assert.deepEqual(chooserState(change('web/src/Pricing.tsx'), TEXT, tools('engineering', ['shownText']), WORDS.gitTerms), {
    tool: 'shownText',
    on: true,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Text' },
    ],
    title: 'Code files show this way in Engineering mode.',
  });
  assert.deepEqual(chooserState(change('ios/RenewalView.swift'), { state: 'large' }, tools('product'), WORDS.plainWords), {
    tool: 'shownText',
    on: false,
    options: [
      { on: false, label: 'Code' },
      { on: true, label: 'Text' },
    ],
    title: 'Code files show this way in Product mode.',
  });
});

test('a translation file\'s chooser offers Diff or Lines, and Text', () => {
  assert.deepEqual(chooserState(change('ios/Localizable.xcstrings'), TEXT, tools('engineering'), WORDS.gitTerms), {
    tool: 'translationsView',
    on: false,
    options: [
      { on: false, label: 'Diff' },
      { on: true, label: 'Text' },
    ],
    title: 'Translation files show this way in Engineering mode.',
  });
  const strings = change('android/app/src/main/res/values-de/strings.xml', { status: 'D' });
  assert.deepEqual(chooserState(strings, TEXT, tools('product', ['translationsView']), WORDS.plainWords), {
    tool: 'translationsView',
    on: true,
    options: [
      { on: false, label: 'Lines' },
      { on: true, label: 'Text' },
    ],
    title: 'Translation files show this way in Product mode.',
  });
});

test('the chooser doesn\'t show for a code or translation file git reads as binary, such as a UTF-16 strings file, or a Git LFS pointer', () => {
  const on = tools('product', ['shownText', 'translationsView']);
  for (const path of ['ios/RenewalView.swift', 'ios/en.lproj/Localizable.strings']) {
    for (const state of ['binary', 'lfs']) assert.equal(chooserState(change(path), { state }, on, WORDS.gitTerms), null, `${path} ${state}`);
  }
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { wholeSides } from '../js/prose-diff.js';
import { translationFormat, translationLeaves, TranslationError } from '../js/translations.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const STRINGS = 'Localizable.strings';
const CATALOG = 'Localizable.xcstrings';
const ANDROID = 'res/values/strings.xml';

const plain = (runs) => runs.map((run) => (run.code ? `\`${run.text}\`` : run.text)).join('');
const rows = (text, path) => translationLeaves(text, path).map((leaf) => [...leaf.cells.map(plain), leaf.lines]);
const texts = (text, path) => translationLeaves(text, path).map((leaf) => plain(leaf.cells.at(-1)));

function refuses(reason, line) {
  return (error) => {
    assert.ok(error instanceof TranslationError, `expected a TranslationError, got ${error}`);
    assert.deepEqual([error.reason, error.line], [reason, line], error.message);
    assert.match(error.message, new RegExp(`on line ${line}$`));
    return true;
  };
}

function startOfApp(path) {
  const { diff } = recordedDiff(loadFixtures('app'), 'Start the app', path, { full: true });
  return wholeSides(findPatch(parsePatch(diff), path)).new.text;
}

test('translationFormat reads strings files and catalogs by extension, ignoring case, and Android strings by their res folder', () => {
  const paths = [
    'ios/de.lproj/Localizable.strings', 'InfoPlist.STRINGS', 'ios/Localizable.xcstrings', 'ios/Localizable.XCSTRINGS',
    'app/src/main/res/values/strings.xml', 'app/src/main/res/values-de/strings.xml', 'app/src/main/res/values-b+sr+Latn/strings.xml',
    'app/src/main/res/values/colors.xml', 'app/src/main/values/strings.xml', 'res/layout/strings.xml', 'res/valuesx/strings.xml', 'strings.xml',
    'Localizable.stringsdict', 'README.md',
  ];
  assert.deepEqual(paths.map(translationFormat), [
    'strings', 'strings', 'catalog', 'catalog', 'android', 'android', 'android', null, null, null, null, null, null, null,
  ]);
});

test('a path of no translation format has no rows', () => {
  assert.deepEqual(translationLeaves('"a" = "A";', 'notes.txt'), []);
});

test('a row is a table row of a code key cell and a text cell, aligned by nothing', () => {
  const [leaf] = translationLeaves('"greeting" = "Hello %@";', STRINGS);

  assert.deepEqual(leaf, {
    type: 'row', header: false, containers: [{ type: 'table', align: [null, null] }], lines: [1, 1],
    cells: [[{ text: 'greeting', code: true }], [{ text: 'Hello ' }, { text: '%@', code: true }]],
  });
});

test('a file\'s rows share one table, as a Markdown table\'s do', () => {
  for (const [text, path] of [
    ['"a" = "A";\n"b" = "B";', STRINGS],
    ['{"sourceLanguage": "en", "strings": {"a": {}, "b": {}}}', CATALOG],
    ['<resources><string name="a">A</string><string name="b">B</string></resources>', ANDROID],
  ]) {
    const [first, second] = translationLeaves(text, path);
    assert.equal(first.containers[0], second.containers[0], path);
  }
});

test('a strings file\'s keys and values are quoted or bare words', () => {
  assert.deepEqual(rows('"title" = "Time to renew";\nquote_button = Quote;\n"a.b-c/d:e$f+g" = "1";\n', STRINGS), [
    ['`title`', 'Time to renew', [1, 1]], ['`quote_button`', 'Quote', [2, 2]], ['`a.b-c/d:e$f+g`', '1', [3, 3]],
  ]);
});

test('a strings file\'s escapes are decoded, \\U as a UTF-16 unit and three octal digits as a character', () => {
  const source = String.raw`"k" = "Say \"hi\" \\ there\nnext\ttab\rret caf\U00E9 \U00e9 \UD83D\UDE00 \101\102 \'q\'";`;

  assert.deepEqual(texts(source, STRINGS), ['Say "hi" \\ there\nnext tab\nret café é 😀 AB \'q\'']);
});

test('a strings file\'s line and block comments are skipped, block comments across lines', () => {
  const source = '/* The renewal\n   screen */\n"a" = /* inline */ "A"; // trailing\n// Buttons\n"b" = "B";\n';

  assert.deepEqual(rows(source, STRINGS), [['`a`', 'A', [3, 3]], ['`b`', 'B', [5, 5]]]);
});

test('a key alone is its own value', () => {
  assert.deepEqual(rows('"Thanks for being with us.";', STRINGS), [['`Thanks for being with us.`', 'Thanks for being with us.', [1, 1]]]);
});

test('two entries on one line both hold it, and an entry spans its key\'s line to its semicolon', () => {
  assert.deepEqual(rows('"a" = "A"; "b" = "B";\n"c"\n  = "C\nD"\n;\n', STRINGS), [
    ['`a`', 'A', [1, 1]], ['`b`', 'B', [1, 1]], ['`c`', 'C\nD', [2, 5]],
  ]);
});

test('a strings file with a byte order mark, or without entries, reads', () => {
  assert.deepEqual(rows('\ufeff"a" = "A";', STRINGS), [['`a`', 'A', [1, 1]]]);
  assert.deepEqual(rows('', STRINGS), []);
  assert.deepEqual(rows('/* nothing */\n', STRINGS), []);
});

test('a strings file missing part of an entry is refused, naming the part and its line', () => {
  assert.throws(() => translationLeaves('"a" = "A";\n= "B";', STRINGS), refuses('expectedKey', 2));
  assert.throws(() => translationLeaves('"a"\n"A";', STRINGS), refuses('expectedEquals', 2));
  assert.throws(() => translationLeaves('"a" =\n;', STRINGS), refuses('expectedValue', 2));
  assert.throws(() => translationLeaves('"a" = "A"\n"b" = "B";', STRINGS), refuses('expectedSemicolon', 2));
  assert.throws(() => translationLeaves('"a" = "A"', STRINGS), refuses('expectedSemicolon', 1));
});

test('a strings file ending inside a string or a comment is refused at its start', () => {
  assert.throws(() => translationLeaves('"a" = "A";\n"b" = "B\n;\n', STRINGS), refuses('unterminatedString', 2));
  assert.throws(() => translationLeaves('"a" = "A\\', STRINGS), refuses('unterminatedString', 1));
  assert.throws(() => translationLeaves('"a" = "A";\n/* open\n', STRINGS), refuses('unterminatedComment', 2));
});

const catalog = (strings, sourceLanguage = 'en') => JSON.stringify({ sourceLanguage, strings, version: '1.0' }, null, 2);
const unit = (value) => ({ stringUnit: { state: 'translated', value } });

test('a catalog\'s rows are each string unit, labelled by its language, in source order', () => {
  const source = catalog({ greeting: { comment: 'On the home screen', localizations: { de: unit('Hallo'), en: unit('Hello') } } });

  assert.deepEqual(rows(source, CATALOG), [['`greeting`', 'de', 'Hallo', [10, 10]], ['`greeting`', 'en', 'Hello', [16, 16]]]);
  assert.deepEqual(translationLeaves(source, CATALOG)[0].containers, [{ type: 'table', align: [null, null, null] }]);
});

test('a catalog key without a unit in the source language gets a row of its own on its key\'s line, before its units', () => {
  const source = catalog({ 'Get a quote': {}, 'Renew now': { localizations: { de: unit('Jetzt verlängern') } }, Thanks: 'x' });

  assert.deepEqual(rows(source, CATALOG), [
    ['`Get a quote`', 'en', 'Get a quote', [4, 4]],
    ['`Renew now`', 'en', 'Renew now', [5, 5]],
    ['`Renew now`', 'de', 'Jetzt verlängern', [10, 10]],
    ['`Thanks`', 'en', 'Thanks', [15, 15]],
  ]);
});

test('a catalog without a source language gives keys no rows of their own', () => {
  assert.deepEqual(rows(JSON.stringify({ strings: { a: {}, b: { localizations: { de: unit('B') } } } }), CATALOG), [['`b`', 'de', 'B', [1, 1]]]);
});

test('a catalog\'s variations and substitutions label their units with every name between the language and the unit', () => {
  const plural = (one, other) => ({ plural: { one: unit(one), other: unit(other) } });
  const source = catalog({
    '%lld pets': { localizations: { en: { variations: plural('%lld pet', '%lld pets') } } },
    summary: {
      localizations: {
        en: {
          ...unit('%#@pets@ renew on %@'),
          substitutions: { arg1: { argNum: 1, formatSpecifier: 'lld', variations: plural('%arg pet', '%arg pets') } },
        },
      },
    },
    'Open now': { localizations: { en: { variations: { device: { mac: unit('Click'), iphone: { variations: plural('Tap one', 'Tap all') } } } } } },
  });

  assert.deepEqual(translationLeaves(source, CATALOG).map((leaf) => leaf.cells.slice(1).map(plain)), [
    ['en · plural · one', '`%lld` pet'],
    ['en · plural · other', '`%lld` pets'],
    ['en', '`%#@pets@` renew on `%@`'],
    ['en · arg1 · plural · one', '`%arg` pet'],
    ['en · arg1 · plural · other', '`%arg` pets'],
    ['en · device · mac', 'Click'],
    ['en · device · iphone · plural · one', 'Tap one'],
    ['en · device · iphone · plural · other', 'Tap all'],
  ]);
});

test('a catalog without a top-level strings object is refused at line 1', () => {
  assert.throws(() => translationLeaves('{\n  "sourceLanguage" : "en"\n}', CATALOG), refuses('noStrings', 1));
  assert.throws(() => translationLeaves('{\n  "strings" : []\n}', CATALOG), refuses('noStrings', 1));
  assert.throws(() => translationLeaves('[\n]', CATALOG), refuses('noStrings', 1));
});

test('a catalog that isn\'t JSON is refused at the line the JSON reader names', () => {
  assert.throws(() => translationLeaves('{\n  "strings" : {\n    "a" : {\n  }\n', CATALOG), refuses('invalidJson', 2));
  assert.throws(() => translationLeaves('{\n  "strings" : {}\n  "version" : "1.0"\n}', CATALOG), refuses('invalidJson', 3));
});

const resources = (body) => `<?xml version="1.0" encoding="utf-8"?>\n<resources>\n${body}\n</resources>\n`;

test('Android strings, plurals items and string-array items are rows, keyed by name, quantity and position from 1', () => {
  const source = resources([
    '  <string name="app_name">PetCover</string>',
    '  <plurals name="pets"><item quantity="one">%d pet</item><item quantity="other">%d pets</item></plurals>',
    '  <string-array name="plans"><item>Basic</item><item>Plus</item></string-array>',
    '  <color name="brand">#ff0000</color>',
    '  <string name="empty"/>',
  ].join('\n'));

  assert.deepEqual(rows(source, ANDROID), [
    ['`app_name`', 'PetCover', [3, 3]],
    ['`pets · one`', '`%d` pet', [4, 4]],
    ['`pets · other`', '`%d` pets', [4, 4]],
    ['`plans · 1`', 'Basic', [5, 5]],
    ['`plans · 2`', 'Plus', [5, 5]],
    ['`empty`', '', [7, 7]],
  ]);
});

test('Android\'s escapes are decoded', () => {
  const source = resources(String.raw`<string name="a">Don\'t say \"hi\"\nor\ttab \@home \?attr \\ caf\u00e9 &amp; &lt;b&gt;</string>`);

  assert.deepEqual(texts(source, ANDROID), ['Don\'t say "hi"\nor tab @home ?attr \\ café & <b>']);
});

test('Android text collapses whitespace outside double quotes, and a text wholly quoted keeps its spaces without its quotes', () => {
  const source = resources([
    '<string name="welcome">"  Welcome back!  "</string>',
    '<string name="loose">  Spaced    out\n    text  </string>',
    '<string name="inner">Say "a   b"   now</string>',
  ].join('\n'));
  const [welcome, loose, inner] = translationLeaves(source, ANDROID).map((leaf) => leaf.cells[1]);

  assert.deepEqual(welcome, [{ text: ' Welcome back! ' }]);
  assert.deepEqual([loose, inner].map(plain), ['Spaced out text', 'Say "a b" now']);
});

test('Android text keeps its child elements\' text in place', () => {
  const source = resources([
    '<string name="highlight">Includes <b>vet visits</b> and dental care</string>',
    '<string name="reminder">Your cover for <xliff:g id="pet" example="Biscuit">%1$s</xliff:g> ends soon.</string>',
    '<string name="ref">@string/app_name</string>',
  ].join('\n'));

  assert.deepEqual(texts(source, ANDROID), ['Includes vet visits and dental care', 'Your cover for `%1$s` ends soon.', '@string/app_name']);
});

test('an Android row spans its start tag\'s line to its end tag\'s', () => {
  const source = resources([
    '<string name="terms">', '  Read the terms', '  before you renew.', '</string>',
    '<plurals name="p">', '  <item', '    quantity="one">One</item>', '</plurals>',
  ].join('\n'));

  assert.deepEqual(rows(source, ANDROID), [['`terms`', 'Read the terms before you renew.', [3, 6]], ['`p · one`', 'One', [8, 9]]]);
});

test('an Android file whose root isn\'t <resources> is refused at the root\'s line', () => {
  assert.throws(() => translationLeaves('<?xml version="1.0"?>\n\n<manifest>\n</manifest>', ANDROID), refuses('notResources', 3));
  assert.throws(() => translationLeaves('<x:resources xmlns:x="u"/>', ANDROID), refuses('notResources', 1));
});

test('an Android file that isn\'t XML is refused at the line the XML reader names', () => {
  assert.throws(() => translationLeaves(resources('<string name="a">Fish & chips</string>'), ANDROID), refuses('invalidXml', 3));
  assert.throws(() => translationLeaves('<resources>\n<string name="a">A</resources>', ANDROID), refuses('invalidXml', 2));
  assert.throws(() => translationLeaves('', ANDROID), refuses('invalidXml', 1));
});

test('the app set\'s English strings file reads as its rows', () => {
  assert.deepEqual(rows(startOfApp('ios/PetCover/en.lproj/Localizable.strings'), 'ios/PetCover/en.lproj/Localizable.strings'), [
    ['`renew.title`', 'Time to renew', [2, 2]],
    ['`renew.reminder`', 'Your cover for `%@` ends soon.', [3, 3]],
    ['`renew_button`', 'Renew now', [6, 6]],
    ['`quote_button`', 'Get a quote', [7, 7]],
    ['`terms.body`', 'Read the "Cover terms" before you renew.\nThey explain what\'s included.', [9, 9]],
    ['`Thanks for being with us.`', 'Thanks for being with us.', [10, 10]],
  ]);
});

test('the app set\'s String Catalog reads as its rows', () => {
  assert.deepEqual(rows(startOfApp('ios/PetCover/Localizable.xcstrings'), CATALOG), [
    ['`%lld pets covered`', 'en · plural · one', '`%lld` pet covered', [12, 12]],
    ['`%lld pets covered`', 'en · plural · other', '`%lld` pets covered', [18, 18]],
    ['`Get a quote`', 'en', 'Get a quote', [26, 26]],
    ['`Renew now`', 'de', 'Jetzt verlängern', [34, 34]],
    ['`Renew now`', 'en', 'Renew now', [40, 40]],
    ['`renew.summary`', 'en', '`%#@pets@` renew on `%@`', [50, 50]],
    ['`renew.summary`', 'en · pets · plural · one', '`%arg` pet', [61, 61]],
    ['`renew.summary`', 'en · pets · plural · other', '`%arg` pets', [67, 67]],
    ['`Thanks for being with us.`', 'en', 'Thanks for being with us.', [82, 82]],
  ]);
});

test('the app set\'s Android strings read as their rows', () => {
  const path = 'android/app/src/main/res/values/strings.xml';

  assert.deepEqual(rows(startOfApp(path), path), [
    ['`app_name`', 'PetCover', [3, 3]],
    ['`renew_title`', 'Time to renew', [4, 4]],
    ['`renew_reminder`', 'Your cover for `%1$s` ends soon.', [5, 5]],
    ['`renew_button`', 'Renew now', [6, 6]],
    ['`quote_button`', 'Get a quote', [7, 7]],
    ['`terms_intro`', 'Read the "Cover terms" before you renew.\nThey explain what\'s included.', [8, 8]],
    ['`welcome`', ' Welcome back! ', [9, 9]],
    ['`plan_highlight`', 'Includes vet visits and dental care', [10, 10]],
    ['`pets_covered · one`', '`%d` pet covered', [12, 12]],
    ['`pets_covered · other`', '`%d` pets covered', [13, 13]],
    ['`plan_names · 1`', 'Basic', [16, 16]],
    ['`plan_names · 2`', 'Plus', [17, 17]],
    ['`plan_names · 3`', 'Premium', [18, 18]],
  ]);
});

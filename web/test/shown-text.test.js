import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { wholeSides } from '../js/prose-diff.js';
import { isShownText, languageOf, shownTextLeaves, textRuns } from '../js/shown-text.js';
import { loadFixtures, recordedDiff, recordedUncommitted } from './helpers.js';

const literal = (fields) => ({ kind: 'string', parts: ['Save your changes'], start: 0, end: 1, callee: null, name: null, role: null, ...fields });
const shown = (fields) => isShownText(literal(fields), 'javascript');
const shape = (text, name = null) => shown({ parts: [text], name });
const plain = (leaf) => leaf.runs.map((run) => (run.code ? `\`${run.text}\`` : run.text)).join('');

function sides(fixtures, subject, path) {
  const whole = wholeSides(findPatch(parsePatch(recordedDiff(fixtures, subject, path, { full: true }).diff), path));
  return [whole.old.text, whole.new.text].map((text) => text.replace(/\n$/, ''));
}

test('languageOf reads a code path\'s extension, ignoring case', () => {
  const languages = ['a.js', 'a.MJS', 'a.cjs', 'src/a.jsx', 'a.ts', 'a.mts', 'a.cts', 'types.d.ts', 'a.TSX', 'README.md', '.js', 'js'].map(languageOf);
  assert.deepEqual(languages, [
    'javascript', 'javascript', 'javascript', 'javascript', 'typescript', 'typescript', 'typescript', 'typescript', 'tsx', null, null, null,
  ]);
  assert.deepEqual(['a.py', 'a.PY', 'App.swift', 'Main.kt', 'build.gradle.kts', 'a.pyc', 'a.kotlin'].map(languageOf), [
    'python', 'python', 'swift', 'kotlin', 'kotlin', null, null,
  ]);
});

test('strings, templates, JSX text and quoted attributes can be shown text, and other kinds can\'t', () => {
  const kinds = ['string', 'template', 'jsxText', 'jsxAttribute', 'tagged', 'bytes', 'doc'];
  assert.deepEqual(kinds.map((kind) => shown({ kind })), [true, true, true, true, false, false, false]);
});

test('a literal with a role isn\'t shown text', () => {
  assert.deepEqual(['module', 'key', 'compare', 'case', null].map((role) => shown({ role })), [false, false, false, false, true]);
});

test('a log or check is told by its callee\'s first segment', () => {
  const logs = [
    'console.log', 'logger.info', 'logging.warning', 'log.debug', 'Log.d', 'LOG.error', 'Logger.shared.info', 'os_log', 'NSLog', 'Timber.e',
    'debugPrint', 'dump', 'assert', 'assertionFailure', 'precondition', 'preconditionFailure', 'fatalError',
  ];
  for (const callee of logs) assert.equal(shown({ callee }), false, callee);
  for (const callee of ['alert', 'toast.show', 'dialog.console', 'print', 'println']) assert.equal(shown({ callee }), true, callee);
});

test('print and println are logs in Swift and Kotlin, and text in Python and JavaScript', () => {
  for (const callee of ['print', 'println', 'print.call']) {
    const verdicts = ['swift', 'kotlin', 'python', 'javascript'].map((language) => isShownText(literal({ callee }), language));
    assert.deepEqual(verdicts, [false, false, true, true], callee);
  }
  assert.equal(isShownText(literal({ callee: 'printer.show' }), 'swift'), true);
});

test('a call that takes a name is told by its callee\'s last segment', () => {
  const calls = [
    'require', 'Image', 'UIImage', 'NSImage', 'Color', 'UIColor', 'URL', 'fetch', 'document.querySelector', 'el.querySelectorAll',
    'document.getElementById', 'document.getElementsByClassName', 'el.addEventListener', 'el.removeEventListener', 'el.setAttribute',
    'el.getAttribute', 'el.removeAttribute', 'localStorage.getItem', 'sessionStorage.setItem', 'storage.removeItem', 'os.getenv',
  ];
  for (const callee of calls) assert.equal(shown({ callee }), false, callee);
  for (const callee of ['require.resolve', 'fetchQuote', 'Image.label']) assert.equal(shown({ callee }), true, callee);
});

test('a literal named by a name that holds code isn\'t shown text', () => {
  const names = [
    'className', 'class', 'style', 'id', 'key', 'ref', 'href', 'src', 'srcSet', 'type', 'name', 'method', 'rel', 'target', 'role', 'as', 'variant',
    'size', 'color', 'icon', 'testID', 'testId', 'systemName', 'systemImage', 'named', 'forKey', 'comment', 'identifier', 'accessibilityIdentifier',
    'font', 'url', 'path', 'route', 'locale', 'lang', 'encoding', 'data-testid', 'aria-hidden', 'aria-describedby',
  ];
  for (const name of names) assert.equal(shown({ name }), false, name);
  const spoken = ['aria-label', 'aria-description', 'aria-placeholder', 'aria-roledescription', 'title', 'placeholder', 'label', null];
  for (const name of spoken) assert.equal(shown({ name }), true, name);
});

test('a text without whitespace is shown when it\'s one word of prose', () => {
  const words = {
    OK: true, Save: true, 'Save!': true, 'Next…': true, 'Name:': true, "Don't": true, 'Sign-in': true, 続ける: true, '続ける。': true, A: true,
    'Content-Type': false, user_id: false, save: false, PetCover: false, ABCDE: false, 'Sign-In-Now': false, '42': false, '': false, '/api': false,
  };
  for (const [text, expected] of Object.entries(words)) assert.equal(shape(text), expected, text);
});

test('a text with whitespace is shown unless it\'s SQL or a list of code words', () => {
  const texts = {
    'Hello world.': true, 'Update your plan': true, 'btn btn-primary': true, 'flex items-center': true, '   ': false,
    'SELECT * FROM pets': false, 'UPDATE pets SET name = ?': false, 'WITH a AS (SELECT 1)': false, 'w-4 h-4': false, 'a.b c_d $x': false,
  };
  for (const [text, expected] of Object.entries(texts)) assert.equal(shape(text), expected, text);
  assert.equal(shape('flex items-center', 'className'), false);
});

test('the shape is read on a text\'s parts without its interpolations', () => {
  assert.equal(shown({ kind: 'template', parts: ['Hi ', { expression: 'user.name' }, '!'] }), true);
  assert.equal(shown({ kind: 'template', parts: [{ expression: 'a' }, '/', { expression: 'b' }] }), false);
  assert.equal(shown({ kind: 'template', parts: [{ expression: 'Thanks for waiting' }] }), false);
});

test('textRuns gives interpolations as code runs, with whitespace as one space, cut at 40 code units', () => {
  assert.deepEqual(textRuns(['Hi ', { expression: 'user.name' }, '!']), [{ text: 'Hi ' }, { text: 'user.name', code: true }, { text: '!' }]);
  assert.deepEqual(textRuns([{ expression: 'a  +\n   b' }]), [{ text: 'a + b', code: true }]);
  const long = 'formatDate(renewsOn, { style: "long", zone: "UTC" })';
  assert.deepEqual(textRuns([{ expression: long }]), [{ text: `${long.slice(0, 40)}…`, code: true }]);
  assert.deepEqual(textRuns([{ expression: `${'a'.repeat(39)}😀b` }]), [{ text: `${'a'.repeat(39)}…`, code: true }]);
});

test('textRuns gives printf-style specifiers as code runs', () => {
  assert.deepEqual(textRuns(['Renew %@ now, %1$s, %lld and 100%%']), [
    { text: 'Renew ' }, { text: '%@', code: true }, { text: ' now, ' }, { text: '%1$s', code: true }, { text: ', ' },
    { text: '%lld', code: true }, { text: ' and 100' }, { text: '%%', code: true },
  ]);
  assert.deepEqual(textRuns(['%-5.2f and %+d']), [{ text: '%-5.2f', code: true }, { text: ' and ' }, { text: '%+d', code: true }]);
  assert.deepEqual(textRuns(['50% off']), [{ text: '50% off' }]);
});

test('textRuns gives String Catalog substitutions and their %arg as whole code runs', () => {
  assert.deepEqual(textRuns(['%#@pets@ renew on %1$#@date@.']), [
    { text: '%#@pets@', code: true }, { text: ' renew on ' }, { text: '%1$#@date@', code: true }, { text: '.' },
  ]);
  assert.deepEqual(textRuns(['%arg pets, %arg.']), [{ text: '%arg', code: true }, { text: ' pets, ' }, { text: '%arg', code: true }, { text: '.' }]);
  assert.deepEqual(textRuns(['%args and %#@ alone']), [{ text: '%args and ' }, { text: '%#@', code: true }, { text: ' alone' }]);
});

test('textRuns gives whitespace runs as one space and keeps decoded line breaks', () => {
  assert.deepEqual(textRuns(['a   b\t c']), [{ text: 'a b c' }]);
  assert.deepEqual(textRuns(['One  \n  two\n\nthree']), [
    { text: 'One' }, { text: '\n', break: true }, { text: 'two' }, { text: '\n', break: true }, { text: '\n', break: true }, { text: 'three' },
  ]);
});

test('shownTextLeaves joins texts sharing a line, with a break between them', () => {
  const leaves = shownTextLeaves('alert("One more"); alert("Two more")\nalert("Three more")', 'a.js');
  assert.deepEqual(leaves, [
    { type: 'paragraph', runs: [{ text: 'One more' }, { text: '\n', break: true }, { text: 'Two more' }], containers: [], lines: [1, 1] },
    { type: 'paragraph', runs: [{ text: 'Three more' }], containers: [], lines: [2, 2] },
  ]);
});

test('shownTextLeaves joins overlapping spans transitively', () => {
  const text = 'x = `First line\nends`; y = "Second one"; z = `Third\nline`\nw = "Fourth one"\n\nv = `Fifth\n`';
  assert.deepEqual(shownTextLeaves(text, 'a.js').map((leaf) => [plain(leaf), leaf.lines]), [
    ['First line\nends\nSecond one\nThird\nline', [1, 3]],
    ['Fourth one', [4, 4]],
    ['Fifth\n', [6, 7]],
  ]);
});

test('shownTextLeaves gives nothing for a path without a language', () => {
  assert.deepEqual(shownTextLeaves('"Hello there"', 'notes.txt'), []);
});

test('the app set\'s JavaScript and TypeScript files show the texts their cases give', () => {
  const app = loadFixtures('app');
  const texts = (path) => {
    const [old, current] = sides(app, 'Start the app', path);
    assert.deepEqual(shownTextLeaves(old, path), []);
    return shownTextLeaves(current, path).map(plain);
  };
  const pricing = texts('web/src/Pricing.tsx');
  assert.deepEqual(pricing, [
    'Cover for every pet', 'A happy dog in the park', '`count` pets covered', 'Hello there, welcome', 'Pick a plan\nfor cats & dogs.',
    'Get a quote for your pet', 'Get a quote',
  ]);
  const api = texts('web/src/api.ts');
  assert.deepEqual(api, ['We couldn\'t get a price right now. Please try again.', 'Your plan\nPer month']);
  const reminders = texts('web/src/reminders.js');
  assert.deepEqual(reminders, [
    '`pet.name`\'s cover ends on `formatDate(renewsOn)`. Renew now to stay covered.', 'Cancel your pet\'s cover? You can rejoin at any time.',
  ]);
  const all = [...pricing, ...api, ...reminders].join('\n');
  const code = ['react', './api', 'pricing.css', 'flex items-center', 'btn', '/images/', '/api/quote', 'POST', 'Quote request failed', 'padding', 'paid'];
  for (const text of code) assert.ok(!all.includes(text), `the shown texts hold ${text}`);
});

test('the book set\'s build script has no shown text on either side', () => {
  const [old, current] = sides(loadFixtures('book'), 'Speed up the build script', 'build.js');
  assert.deepEqual([shownTextLeaves(old, 'build.js'), shownTextLeaves(current, 'build.js')], [[], []]);
});

test('the app set\'s Swift, Kotlin and Python files show the texts their cases give', () => {
  const app = loadFixtures('app');
  const texts = (path) => {
    const [old, current] = sides(app, 'Start the app', path);
    assert.deepEqual(shownTextLeaves(old, path), []);
    return shownTextLeaves(current, path);
  };
  const view = texts('ios/PetCover/RenewalView.swift');
  assert.deepEqual(view.map(plain), [
    'Your cover for `plan.petName` ends on `renewsOn`.', 'Renew before it ends', 'Thanks for being with us.', 'Renew now', 'Read the terms',
    'Renewal confirmed', 'OK', 'We\'ll email you a receipt.', 'Cover renews every year on the same date.\nYou can cancel at any time before it renews.',
    'Tap "Renew" to keep `plan.petName` covered.', 'Lapsed',
  ]);
  const screen = texts('android/app/src/main/java/com/petcover/RenewalScreen.kt');
  assert.deepEqual(screen.map(plain), [
    'Your cover ends in `days` days', 'You\'re on the `plan.name` plan', 'Renew now', 'Cover renews every year on the same date.\nYou can cancel at any time.',
    'Active', 'Lapsed',
  ]);
  const reminders = texts('server/reminders.py').map(plain);
  assert.deepEqual(reminders, [
    'Your pet\'s cover is ending soon',
    'Hi `customer.name`,\n\nYour cover for `customer.pet` ends on `customer.renews_on`. Renew today to keep it as it is.\n'
      + 'Your reference is {`customer.reference`}.\n\nThe PetCover team',
    'Reminder sent',
  ]);
  const prices = texts('server/prices.py').map(plain);
  assert.deepEqual(prices, ['A plan needs at least one month.']);
  const worker = recordedUncommitted(app, 'android/app/src/main/java/com/petcover/ReminderWorker.kt');
  const workerText = wholeSides(findPatch(parsePatch(worker.diff), worker.change.path)).new.text.replace(/\n$/, '');
  assert.deepEqual(shownTextLeaves(workerText, worker.change.path).map(plain), [
    '`petName`\'s cover ends soon', 'Renew in the next `days` days to keep `petName` covered.',
  ]);

  const all = [...view, ...screen].map(plain).concat(reminders, prices).join('\n');
  const code = [
    'com.petcover', 'petcover.example.com', 'logo', 'pawprint', 'Renew tapped', 'renewTapped', 'Status is active', 'Shown above', 'green', 'gray',
    'RenewalScreen', 'Showing renewal', 'Status:', 'basic', 'active', 'Renewal reminder emails', 'Send the renewal', 'Sent a reminder',
    'templates', 'PetCover Ltd', 'status', '0.01',
  ];
  for (const text of code) assert.ok(!all.includes(text), `the shown texts hold ${text}`);
});

test('a multi-line text\'s leaf runs from its opening to its closing delimiter', () => {
  const app = loadFixtures('app');
  const leafOf = (path, text) => {
    const [, current] = sides(app, 'Start the app', path);
    const lines = current.split('\n');
    const leaf = shownTextLeaves(current, path).find((candidate) => plain(candidate).startsWith(text));
    return [lines[leaf.lines[0] - 1].trim(), lines[leaf.lines[1] - 1].trim(), leaf.lines[1] - leaf.lines[0]];
  };
  assert.deepEqual(leafOf('ios/PetCover/RenewalView.swift', 'Cover renews'), ['private let terms = """', '"""', 4]);
  assert.deepEqual(leafOf('android/app/src/main/java/com/petcover/RenewalScreen.kt', 'Cover renews'), ['private val terms = """', '""".trimIndent()', 3]);
});

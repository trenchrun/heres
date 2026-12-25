import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseLog } from '../js/parse.js';
import {
  commentMark,
  commentsOnSide,
  elementLines,
  htmlTags,
  isOnLivePlace,
  keepEditor,
  marginOrder,
  offersPin,
  pageCommentFields,
  pageSource,
  pinsParams,
  reportedSelection,
  sidePage,
} from '../js/site-comments.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const start = (name, line, fields = {}) => ({ type: 'start', name, attributes: {}, line, lastLine: line, selfClosing: false, ...fields });
const end = (name, line, lastLine = line) => ({ type: 'end', name, attributes: {}, line, lastLine, selfClosing: false });
const names = (source) => htmlTags(source).map((tag) => `${tag.type === 'end' ? '/' : ''}${tag.name}`);

test('tags come in source order with their names and lines', () => {
  assert.deepEqual(htmlTags('<p>One</p>\n<br>'), [start('p', 1), end('p', 1), start('br', 2)]);
});

test('comments, the doctype, CDATA and processing instructions hold no tags', () => {
  const source = '<!doctype html><!-- <div> --><![CDATA[ <span> ]]><?xml <em>?><p>';

  assert.deepEqual(names(source), ['p']);
});

test('the contents of script, style, textarea and title hold no tags, whatever the end tag\'s case', () => {
  const source = '<script>if (a <b) "<div>"</SCRIPT ><style>a::after { content: "<i>" }</style>'
    + '<textarea><p></textarea><title><b>Hi</title/><em>';

  assert.deepEqual(names(source), ['script', '/script', 'style', '/style', 'textarea', '/textarea', 'title', '/title', 'em']);
});

test('a script without its end tag ends the tags', () => {
  assert.deepEqual(names('<script>let a = "<div>";'), ['script']);
});

test('a > inside a quoted value doesn\'t end the tag', () => {
  const [tag] = htmlTags('<a title="a > b" data-x=\'<c>\'>');

  assert.deepEqual(tag.attributes, { title: 'a > b', 'data-x': '<c>' });
});

test('unquoted and bare attributes read their value, or an empty one', () => {
  const [tag] = htmlTags('<input type=checkbox checked value = 3 disabled>');

  assert.deepEqual(tag.attributes, { type: 'checkbox', checked: '', value: '3', disabled: '' });
});

test('names are lowercase, and the first of a repeated attribute wins', () => {
  const [tag] = htmlTags('<DIV ID="first" Class=a id="second">');

  assert.deepEqual([tag.name, tag.attributes], ['div', { id: 'first', class: 'a' }]);
});

test('values decode the named, decimal and hex references, and leave others as they are', () => {
  const [tag] = htmlTags('<p title="&amp;&lt;&gt;&quot;&#39;&#233;&#x1F436;&nbsp;&#0;">');

  assert.equal(tag.attributes.title, '&<>"\'é🐶&nbsp;\uFFFD');
});

test('a start tag over several lines runs from the line of < to the line of >', () => {
  const [tag] = htmlTags('\n<div\n  class="card"\n>');

  assert.deepEqual([tag.line, tag.lastLine], [2, 4]);
});

test('CRLF and a lone CR each break one line', () => {
  assert.deepEqual(htmlTags('<a>\r\n<b>\r<c>\n\r\n<d>').map((tag) => tag.line), [1, 2, 3, 5]);
});

test('a tag ending in /> is self-closing, and an unquoted value keeps its slash', () => {
  const [svg, link] = htmlTags('<path d="M0 0"/><a href=b/>');

  assert.deepEqual([svg.selfClosing, link.selfClosing, link.attributes.href], [true, false, 'b/']);
});

test('end tags have a name and no attributes', () => {
  assert.deepEqual(htmlTags('<p>\n</P\n class="x">').at(-1), end('p', 2, 3));
});

test('an unterminated tag at the end is dropped', () => {
  assert.deepEqual(names('<p>One</p><div class="open'), ['p', '/p']);
  assert.deepEqual(names('<p>One<a href=x'), ['p']);
});

test('a < not followed by a letter is text', () => {
  assert.deepEqual(names('<p>1 < 2 <3 </ p>< b>'), ['p']);
});

const element = (tag, index, fields = {}) => ({ tag, index, id: null, classes: null, path: `${tag}:nth-of-type(${index + 1})`, html: `<${tag}>`, ...fields });

test('an element\'s lines are those of the start tag at its index, through its end tag', () => {
  const source = '<p>One</p>\n<p class="lead">\n  Two\n</p>';

  assert.deepEqual(elementLines(source, element('P', 1, { classes: 'lead' })), { start: 2, end: 4 });
});

test('an element a script added before its tag is found by its id and class', () => {
  const source = '<div>Header</div>\n<div class="sale">Sale</div>';

  assert.deepEqual(elementLines(source, element('div', 2, { classes: 'sale' })), { start: 2, end: 2 });
});

test('no tag is the element\'s when its index doesn\'t match and two tags share its attributes', () => {
  const source = '<li class="item">A</li>\n<li class="item">B</li>';

  assert.equal(elementLines(source, element('li', 5, { classes: 'item' })), null);
});

test('an element made by a script has no tag', () => {
  assert.equal(elementLines('<div id="app"></div>', element('section', 0, { id: 'made' })), null);
});

test('an element whose index a script shifted is the tag holding its quote among those sharing its attributes', () => {
  const source = '<div>Header</div>\n<div>\n  Our <b>plans</b> &amp; prices\n</div>\n<div>Footer</div>';

  assert.deepEqual(elementLines(source, element('div', 2), 'Our plans & prices'), { start: 2, end: 4 });
  assert.deepEqual(elementLines(source, element('div', 3), 'plans &…'), { start: 2, end: 4 });
});

test('no tag is the element\'s when its index is shifted and two tags sharing its attributes hold its quote', () => {
  const source = '<div>\n<div>Plans</div>\n</div>\n<div>Prices</div>';

  assert.equal(elementLines(source, element('div', 2), 'Plans'), null);
});

test('the tag at an element\'s index stays its own when no tag holds its quote, as when a script wrote the text', () => {
  const source = '<span class="year"></span>\n<span class="year"></span>';

  assert.deepEqual(elementLines(source, element('span', 1, { classes: 'year' }), '2026'), { start: 2, end: 2 });
});

test('a nested element of the same name ends at the end tag closing it', () => {
  const source = '<div id="outer">\n  <div>\n    <div/>\n  </div>\n</div>\n<div></div>';

  assert.deepEqual(elementLines(source, element('div', 0, { id: 'outer' })), { start: 1, end: 5 });
  assert.deepEqual(elementLines(source, element('div', 1)), { start: 2, end: 4 });
});

test('a void element or a self-closing tag ends at its own last line', () => {
  const source = '<img\n  src="a.png">\n<p>Text</p>\n<circle r="1"\n/>';

  assert.deepEqual(elementLines(source, element('img', 0)), { start: 1, end: 2 });
  assert.deepEqual(elementLines(source, element('circle', 0)), { start: 4, end: 5 });
});

test('an element without a closing end tag ends at its start tag\'s last line', () => {
  const source = '<p>One\n<p>Two\n</div>';

  assert.deepEqual(elementLines(source, element('p', 0)), { start: 1, end: 1 });
});

const website = loadFixtures('website');
const { commits } = parseLog(website.requests.find((entry) => entry.kind === 'log').reply.data);
const sourceAt = (subject, path) => pageSource(recorded(website, 'content', { hash: commits.find((commit) => commit.subject === subject).hash, path }));

test('elements\' lines on the website set\'s plans page at a recorded commit', () => {
  const source = sourceAt('Fix a typo on the plans page', 'plans.html');

  assert.deepEqual(
    [element('h1', 0), element('p', 2), element('link', 0), element('title', 0)].map((target) => elementLines(source, target)),
    [{ start: 4, end: 4 }, { start: 9, end: 9 }, { start: 3, end: 3 }, { start: 2, end: 2 }],
  );
});

test('elements\' lines on the website set\'s home page, the banner found by its class after a script adds a div', () => {
  const source = sourceAt('Add the spring sale banner', 'index.html');

  assert.deepEqual(elementLines(source, element('div', 1, { classes: 'sale' })), { start: 4, end: 4 });
  assert.deepEqual(elementLines(source, element('a', 0)), { start: 7, end: 7 });
});

test('the working tree\'s page reads from its content reply', () => {
  const source = pageSource(recorded(website, 'content', { path: 'plans.html' }));

  assert.deepEqual(elementLines(source, element('h1', 0)), { start: 4, end: 4 });
});

test('a page\'s source replaces invalid UTF-8, and an absent or too large file has none', () => {
  assert.equal(pageSource({ working: '3\n', content: 'w6n/' }), 'é\uFFFD');
  assert.equal(pageSource({ working: '', content: '' }), null);
  assert.equal(pageSource({ working: '20000000\n', content: '' }), null);
});

const words = WORDS.plainWords;
const pinned = { quote: 'Pinned text', element: element('h1', 0, { path: 'body > h1', html: '<h1>Our plans</h1>' }) };
const fieldsOf = (overrides) =>
  pageCommentFields({ previewSide: 'after', page: '/plans.html', place: { file: 'plans.html' }, mark: pinned, source: null, words, ...overrides });

test('a page comment holds the page, the file and the side, old for Before and new for After', () => {
  assert.deepEqual(fieldsOf({ mark: null }), { fields: { page: '/plans.html', file: 'plans.html', side: 'new' } });
  assert.equal(fieldsOf({ mark: null, previewSide: 'before' }).fields.side, 'old');
});

test('a mark adds its quote, its element\'s path and HTML, and the element\'s lines on the side', () => {
  const source = '<!doctype html>\n<h1>Our plans</h1>';

  assert.deepEqual(fieldsOf({ previewSide: 'before', source }), {
    fields: {
      page: '/plans.html',
      file: 'plans.html',
      side: 'old',
      quote: 'Pinned text',
      element: { path: 'body > h1', html: '<h1>Our plans</h1>' },
      lines: { side: 'old', start: 2, end: 2 },
    },
  });
});

test('a long quote, path and HTML are cut, and the quote\'s whitespace runs are one space', () => {
  const long = { quote: `  A\n\tquote ${'word '.repeat(300)}`, element: element('p', 0, { path: 'p'.repeat(600), html: `<p>${'x'.repeat(600)}` }) };
  const { fields } = fieldsOf({ mark: long });

  assert.deepEqual([fields.quote.slice(0, 8), fields.quote.length <= 1000, fields.quote.endsWith('word…')], ['A quote ', true, true]);
  assert.deepEqual([fields.element.path.length, fields.element.html.length, fields.element.html.at(-1)], [500, 500, '…']);
});

test('a pinned element without text has no quote', () => {
  for (const quote of [null, ' \n ']) assert.equal('quote' in fieldsOf({ mark: { ...pinned, quote } }).fields, false, String(quote));
});

test('a mark has no lines without the file\'s source, or when no tag is its element\'s', () => {
  assert.equal('lines' in fieldsOf({ source: null }).fields, false);
  assert.equal('lines' in fieldsOf({ source: '<p>No heading</p>' }).fields, false);
});

test('an address that isn\'t in the version refuses comments', () => {
  assert.deepEqual(fieldsOf({ place: null }), { refused: words.site.notInVersion });
});

test('a side\'s page is the file it serves, or on a server its address without the fragment', () => {
  assert.deepEqual(sidePage({ file: 'plans.html', address: '/plans.html#cats', live: false }), { file: 'plans.html' });
  assert.deepEqual(sidePage({ file: null, address: '/quotes?pet=cat#price', live: true }), { page: '/quotes?pet=cat' });
});

test('a side\'s page is unknown for an address without a file in the version, and on a server before its first address', () => {
  assert.equal(sidePage({ file: null, address: '/missing', live: false }), null);
  assert.equal(sidePage({ file: null, address: null, live: true }), null);
});

test('a picture\'s page is its address without the fragment, on either side', () => {
  assert.deepEqual(sidePage({ file: null, address: '/quotes?pet=cat#price', live: false, picture: true }), { page: '/quotes?pet=cat' });
  assert.equal(sidePage({ file: null, address: null, live: false, picture: true }), null);
});

const quotesPage = { page: '/quotes', place: { page: '/quotes' } };

test('a comment on a server\'s page holds the page and the new side, without a file', () => {
  assert.deepEqual(fieldsOf({ ...quotesPage, mark: null }), { fields: { page: '/quotes', side: 'new' } });
});

test('a comment on a picture holds its page and its side, old for Before, without a file', () => {
  assert.deepEqual(fieldsOf({ ...quotesPage, mark: null, previewSide: 'before' }), { fields: { page: '/quotes', side: 'old' } });
  assert.deepEqual(fieldsOf({ ...quotesPage, mark: null, previewSide: 'after' }), { fields: { page: '/quotes', side: 'new' } });
});

test('a mark on a server\'s page adds its quote and element, without a file or lines', () => {
  assert.deepEqual(fieldsOf(quotesPage), {
    fields: { page: '/quotes', side: 'new', quote: 'Pinned text', element: { path: 'body > h1', html: '<h1>Our plans</h1>' } },
  });
});

const HASH = 'a'.repeat(40);
const shownCommit = { kind: 'commit', hash: HASH, parent: 'b'.repeat(40), firstParent: 'b'.repeat(40) };
const comment = (key, fields = {}) =>
  ({ key, number: null, commit: HASH, file: 'plans.html', page: '/plans.html', side: 'new', text: 'Look', reply: null, ...fields });

test('a side shows the comments on what\'s shown, on its file and its side', () => {
  const comments = [
    comment(1),
    comment(2, { file: 'index.html', page: '/' }),
    comment(3, { side: 'old' }),
    comment(4, { commit: 'c'.repeat(40) }),
    comment(5, { page: undefined, lines: { side: 'new', start: 1, end: 1 } }),
    comment(6, { page: '/plans.html?tab=dogs' }),
  ];

  assert.deepEqual(commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place: { file: 'plans.html' } }).map(({ key }) => key), [1, 6]);
  assert.deepEqual(commentsOnSide(comments, { shown: shownCommit, previewSide: 'before', place: { file: 'plans.html' } }).map(({ key }) => key), [3]);
  assert.deepEqual(commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place: null }), []);
});

test('After adds the older comments on pages of its file, whatever their side; Before shows none of them', () => {
  const older = [
    comment(1, { commit: 'c'.repeat(40), quote: 'Our plans' }),
    comment(2, { commit: 'c'.repeat(40), side: 'old', element: { path: 'body > h1', html: '<h1>' } }),
    comment(3, { commit: 'c'.repeat(40), file: 'index.html', page: '/', quote: 'Welcome' }),
    comment(4, { commit: 'c'.repeat(40), page: undefined, quote: 'Our plans' }),
  ];
  const onSide = (previewSide) => commentsOnSide([comment(5)], { shown: shownCommit, previewSide, place: { file: 'plans.html' }, older }).map(({ key }) => key);

  assert.deepEqual([onSide('after'), onSide('before')], [[5, 1, 2], []]);
});

const onServer = (key, fields = {}) => comment(key, { file: undefined, page: '/quotes', ...fields });

test('a server\'s page shows the comments without a file on its address, whose query counts', () => {
  const comments = [onServer(1), onServer(2, { page: '/quotes?pet=cat' }), onServer(3, { page: '/' }), comment(4, { page: '/quotes' })];
  const onPage = (page) => commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place: { page } }).map(({ key }) => key);

  assert.deepEqual([onPage('/quotes'), onPage('/quotes?pet=cat')], [[1], [2]]);
});

test('a server\'s page shows the older comments on its address too', () => {
  const older = [
    onServer(1, { commit: 'c'.repeat(40), quote: 'Get a quote' }),
    onServer(2, { commit: 'c'.repeat(40), page: '/', quote: 'Welcome' }),
    comment(3, { commit: 'c'.repeat(40), page: '/quotes', quote: 'Get a quote' }),
  ];
  const shown = commentsOnSide([onServer(4)], { shown: shownCommit, previewSide: 'after', place: { page: '/quotes' }, older });

  assert.deepEqual(shown.map(({ key }) => key), [4, 1]);
});

test('a version\'s picture shows the comments made on its live page, one with a pin as changed since', () => {
  const comments = [onServer(1), onServer(2, { quote: 'Get a quote', element: { path: 'body > h1', html: '<h1>' } }), onServer(3, { side: 'old' })];
  const place = sidePage({ file: null, address: '/quotes', live: false, picture: true });
  const shown = commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place });

  assert.deepEqual(marginOrder(shown, new Map()).map(({ comment: { key }, located }) => `${key} ${located.state}`), ['1 page', '2 changedSince']);
});

test('a page\'s comments show whether or not a slash ends its address\'s path', () => {
  const comments = [onServer(1, { page: '/quotes/?pet=cat' }), onServer(2, { page: '/quotes/' })];
  const onPage = (page) => commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place: { page } }).map(({ key }) => key);

  assert.deepEqual([onPage('/quotes?pet=cat'), onPage('/quotes')], [[1], [2]]);
});

test('a file\'s page leaves out the comments on a server\'s page at the same address', () => {
  const comments = [comment(1), onServer(2, { page: '/plans.html' })];

  assert.deepEqual(commentsOnSide(comments, { shown: shownCommit, previewSide: 'after', place: { file: 'plans.html' } }).map(({ key }) => key), [1]);
});

const unchanged = { newest: HASH, unchanged: true };

test('a server shows the place of a comment on the working tree, and on the newest version while nothing changed since', () => {
  const uncommitted = { commit: undefined, uncommitted: true };

  assert.equal(isOnLivePlace(onServer(1), unchanged), true);
  assert.equal(isOnLivePlace(onServer(1, uncommitted), { newest: HASH, unchanged: false }), true);
  assert.equal(isOnLivePlace(onServer(1, { ...uncommitted, base: 'b'.repeat(40) }), { newest: HASH, unchanged: false }), true);
});

test('a server doesn\'t show the place of a comment on an older or changed version, or on a range between commits', () => {
  assert.equal(isOnLivePlace(onServer(1, { commit: 'c'.repeat(40) }), unchanged), false);
  assert.equal(isOnLivePlace(onServer(1), { newest: HASH, unchanged: false }), false);
  assert.equal(isOnLivePlace(onServer(1, { base: 'b'.repeat(40) }), unchanged), false);
});

test('a version\'s pictures show the place of its comments, on a range ending at it too, but not of one without pictures', () => {
  const [older, base] = ['c'.repeat(40), 'b'.repeat(40)];
  const pictures = new Map([[older, [{ address: '/', takenAt: 0, cut: [] }]], [base, []]]);

  assert.equal(isOnLivePlace(onServer(1, { commit: older }), unchanged, pictures), true);
  assert.equal(isOnLivePlace(onServer(1, { commit: older, base, side: 'old' }), unchanged, pictures), true);
  assert.equal(isOnLivePlace(onServer(1, { commit: base }), unchanged, pictures), false);
  assert.equal(isOnLivePlace(onServer(1, { commit: 'd'.repeat(40) }), unchanged, pictures), false);
});

test('Pin is offered while a side is live or from files, not with pictures alone', () => {
  const picture = { pictures: HASH };

  assert.equal(offersPin({ before: picture, after: { origin: 'http://localhost:3000' } }), true);
  assert.equal(offersPin({ before: null, after: { hash: HASH } }), true);
  assert.equal(offersPin({ before: picture, after: picture }), false);
  assert.equal(offersPin({ before: null, after: picture }), false);
});

test('the margin puts page comments first, found ones by their pin\'s top, then those not found, ties in step order', () => {
  const comments = [
    comment(1, { quote: 'Low' }),
    comment(2, { number: 2, element: { path: 'p', html: '<p>' } }),
    comment(3),
    comment(4, { quote: 'Gone' }),
    comment(5, { number: 1, quote: 'High' }),
    comment(6, { number: 3, quote: 'Same top' }),
    comment(7, { number: 4 }),
  ];
  const pins = new Map([[1, { found: true, top: 300 }], [2, { found: true, top: 120 }], [4, { found: false, top: 0 }], [5, { found: true, top: 120 }],
    [6, { found: true, top: 40 }]]);

  assert.deepEqual(
    marginOrder(comments, pins).map(({ comment: { key }, located }) => `${key} ${located.state}`),
    ['7 page', '3 page', '6 found', '5 found', '2 found', '1 found', '4 changedSince'],
  );
});

test('a comment the side hasn\'t reported a pin for isn\'t found', () => {
  assert.deepEqual(marginOrder([comment(1, { quote: 'Text' })], new Map()).map(({ located }) => located), [{ state: 'changedSince' }]);
});

const entry = (place, state = 'found') => ({ comment: place, located: { state } });
const keys = (entries) => ({ before: entries.before.map(({ comment: { key } }) => key), after: entries.after.map(({ comment: { key } }) => key) });

test('an open editor stays last in its side\'s margin once its side shows another page', () => {
  const place = comment(null, { side: 'old', quote: 'Basic' });
  const entries = { before: [entry(comment(1, { side: 'old' }))], after: [entry(comment(2))] };

  assert.deepEqual(keys(keepEditor(entries, place, null)), { before: [1, null], after: [2] });
  assert.deepEqual(keepEditor(entries, place, null).before.at(-1), { comment: place, located: { state: 'page' } });
});

test('in One at a time, an open editor on the side not shown moves to the shown side\'s margin', () => {
  const place = comment(null, { side: 'old', quote: 'Basic' });
  const entries = { before: [entry(place)], after: [entry(comment(2))] };

  assert.deepEqual(keys(keepEditor(entries, place, 'after')), { before: [], after: [2, null] });
});

test('an editor already in a drawn margin, on a new comment or a draft, stays where it is', () => {
  const draft = comment(3, { quote: 'Basic' });
  const entries = { before: [], after: [entry(draft), entry(comment(2))] };

  assert.equal(keepEditor(entries, draft, null), entries);
  assert.equal(keepEditor(entries, draft, 'after'), entries);
});

test('no editor, or one on a comment without a page, leaves the margin as it is', () => {
  const entries = { before: [], after: [entry(comment(2))] };

  assert.equal(keepEditor(entries, null, null), entries);
  assert.equal(keepEditor(entries, comment(null, { page: undefined, lines: { side: 'new', start: 1, end: 1 } }), null), entries);
});

test('the pins leave out page comments, number sent comments and mark the current one', () => {
  const element = { path: 'body > h1', html: '<h1>Our plans</h1>' };
  const comments = [comment(1, { number: 1, quote: 'Our plans', element }), comment(2), comment(3, { quote: 'Dogs' })];

  assert.deepEqual(pinsParams('after', comments, { current: 3, editor: null }), {
    side: 'after',
    pins: [
      { key: 1, number: 1, quote: 'Our plans', element, current: false },
      { key: 3, number: null, quote: 'Dogs', current: true },
    ],
  });
});

test('a new comment\'s editor with a mark adds a pending pin without key or number, which is the current one', () => {
  const editor = { key: null, place: comment(null, { quote: 'Basic' }), text: '' };
  const { pins } = pinsParams('before', [comment(1, { number: 1, quote: 'Cats' })], { current: 1, editor });

  assert.deepEqual(pins, [{ key: 1, number: 1, quote: 'Cats', current: false }, { key: null, number: null, quote: 'Basic', current: true }]);
});

test('an editor on a page, or on a draft, adds no pin', () => {
  const draft = comment(1, { quote: 'Cats' });
  const page = { key: null, place: comment(null), text: '' };

  assert.deepEqual(pinsParams('after', [draft], { current: 1, editor: page }).pins.map(({ key, current }) => [key, current]), [[1, true]]);
  assert.equal(pinsParams('after', [draft], { current: 1, editor: { key: 1, place: draft, text: 'Look' } }).pins.length, 1);
});

const selection = (quote, order) => ({
  quote,
  element: { tag: 'p', index: 0, id: null, classes: null, path: 'body > p', html: '<p>' },
  rect: { x: 1, y: 2, width: 3, height: 4 },
  order,
});

test('a selection reported again where it was keeps its order, with its new box', () => {
  const { quote, element } = selection('Basic', 2);
  const rect = { x: 1, y: -298, width: 3, height: 4 };

  assert.deepEqual(reportedSelection(selection('Basic', 2), { quote, element, rect }, 7), { quote, element, rect, order: 2 });
});

test('a selection of other text, or of the same text in another element, takes the new order', () => {
  const { element, rect } = selection('Basic', 2);
  const moved = { ...element, path: 'body > main > p' };

  const other = reportedSelection(selection('Basic', 2), { quote: 'Care', element, rect }, 7);
  const elsewhere = reportedSelection(selection('Basic', 2), { quote: 'Basic', element: moved, rect }, 8);

  assert.deepEqual([other.order, elsewhere.order], [7, 8]);
  assert.equal(reportedSelection(null, { quote: 'Basic', element, rect }, 3).order, 3);
});

test('a selection that empties leaves none', () => {
  assert.equal(reportedSelection(selection('Basic', 2), { quote: null }, 7), null);
});

test('with no selection, Comment comments on the shown side\'s page', () => {
  assert.deepEqual([commentMark({ before: null, after: null }, 'after'), commentMark({ before: null, after: null }, 'before')], [
    { previewSide: 'after', mark: null },
    { previewSide: 'before', mark: null },
  ]);
});

test('Comment uses a side\'s selection, whichever side is shown', () => {
  const { quote, element, rect } = selection('Basic', 1);

  assert.deepEqual(commentMark({ before: selection('Basic', 1), after: null }, 'after'), { previewSide: 'before', mark: { quote, element, rect } });
});

test('Comment uses the more recently reported of two selections', () => {
  const selections = { before: selection('Basic', 2), after: selection('Care for every paw', 5) };

  assert.deepEqual([commentMark(selections, 'before').previewSide, commentMark({ ...selections, before: selection('Basic', 6) }, 'after').previewSide], [
    'after',
    'before',
  ]);
});

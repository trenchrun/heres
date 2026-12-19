import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseXml, textOf, xmlTokens, XmlError } from '../js/xml.js';

const withoutStart = ({ start, ...token }) => token;
const tokens = (text) => [...xmlTokens(text)].map(withoutStart);
const open = (name, attributes = {}, { prefix = null, selfClosing = false } = {}) => ({
  type: 'open', name, prefix, attributes: new Map(Object.entries(attributes)), selfClosing,
});
const close = (name, prefix = null) => ({ type: 'close', name, prefix });
const text = (value) => ({ type: 'text', text: value });

function refuses(reason, line, pattern) {
  return (error) => {
    assert.ok(error instanceof XmlError, `expected an XmlError, got ${error}`);
    assert.equal(error.reason, reason, error.message);
    assert.equal(error.line, line, error.message);
    assert.match(error.message, pattern);
    return true;
  };
}

test('xmlTokens yields start, end and empty-element tags and the text between them', () => {
  assert.deepEqual(tokens('<row r="1"><c>12</c><c/></row>'), [
    open('row', { r: '1' }), open('c'), text('12'), close('c'), open('c', {}, { selfClosing: true }), close('row'),
  ]);
});

test('each token starts at its tag\'s < or its text\'s first character, counted before references are decoded', () => {
  const source = '<?xml version="1.0"?>\n<a k="&amp;">&lt;b&gt; one\n  two<b/><![CDATA[x]]></a>';
  const starts = [...xmlTokens(source)].map((token) => [token.type, token.start, source.slice(token.start, token.start + 4)]);

  assert.deepEqual(starts, [
    ['open', 22, '<a k'], ['text', 35, '&lt;'], ['open', 54, '<b/>'], ['text', 67, 'x]]>'], ['close', 71, '</a>'],
  ]);
});

test('the XML declaration, processing instructions and comments are skipped', () => {
  assert.deepEqual(tokens('<?xml version="1.0" encoding="UTF-8"?>\r\n<!-- made by hand --><a><?pi data?>x<!-- <b> -->y</a>\n'), [
    open('a'), text('x'), text('y'), close('a'),
  ]);
});

test('a name\'s prefix is split from it, and attributes keep their qualified names', () => {
  assert.deepEqual(tokens('<x:sheet name="Q3" r:id="rId3"></x:sheet>'), [
    open('sheet', { name: 'Q3', 'r:id': 'rId3' }, { prefix: 'x' }), close('sheet', 'x'),
  ]);
});

test('attributes take single or double quotes, with spaces around their equals sign, and either quote inside the other', () => {
  assert.deepEqual(tokens(`<a one="it's" two = 'say "hi"'\n three=""/>`), [
    open('a', { one: "it's", two: 'say "hi"', three: '' }, { selfClosing: true }),
  ]);
});

test('the predefined entities and character references are decoded in text and attributes', () => {
  assert.deepEqual(tokens('<a t="&lt;&amp;&gt;">&quot;&apos;&#65;&#x1F600;&#xe9;</a>'), [
    open('a', { t: '<&>' }), text('"\'A😀é'), close('a'),
  ]);
});

test('CDATA is text, kept as written', () => {
  assert.deepEqual(tokens('<f><![CDATA[A1<B2 && "x"]]>!</f>'), [open('f'), text('A1<B2 && "x"'), text('!'), close('f')]);
});

test('line ends in text read as line feeds', () => {
  assert.deepEqual(tokens('<t>one\r\ntwo\rthree</t>'), [open('t'), text('one\ntwo\nthree'), close('t')]);
});

test('a DOCTYPE is refused, so no entity is defined or expanded', () => {
  const bomb = '<?xml version="1.0"?>\n<!DOCTYPE lolz [<!ENTITY lol "lol">]>\n<lolz>&lol;</lolz>';

  assert.throws(() => tokens(bomb), refuses('doctype', 2, /DOCTYPE/));
  assert.throws(() => parseXml(bomb), refuses('doctype', 2, /DOCTYPE/));
});

test('an undefined entity and a reference without its semicolon are refused with their line', () => {
  assert.throws(() => tokens('<a>\n&nbsp;</a>'), refuses('malformed', 2, /&nbsp;/));
  assert.throws(() => tokens('<a t="&#xZZ;"/>'), refuses('malformed', 1, /reference/));
  assert.throws(() => tokens('<a>fish & chips</a>'), refuses('malformed', 1, /reference/));
});

test('an end tag that doesn\'t match its start tag is refused, naming the expected one', () => {
  assert.throws(() => tokens('<a>\n<b>\n</a>'), refuses('malformed', 3, /expected <\/b>/));
  assert.throws(() => tokens('<x:a></a>'), refuses('malformed', 1, /expected <\/x:a>/));
});

test('an element left unclosed is refused at the end of the document', () => {
  assert.throws(() => tokens('<a>\n<b>\n</b>\n'), refuses('malformed', 4, /expected <\/a>/));
  assert.throws(() => tokens('<a>\n<b'), refuses('malformed', 2, /expected/));
});

test('text or a second element after the root is refused', () => {
  assert.throws(() => tokens('<a/>\n<b/>'), refuses('malformed', 2, /after the root/));
  assert.throws(() => tokens('<a></a>\ntail'), refuses('malformed', 2, /after the root/));
  assert.throws(() => tokens('lead<a/>'), refuses('malformed', 1, /before the root/));
  assert.throws(() => tokens('\n  \n'), refuses('malformed', 3, /root element/));
});

test('a < inside an attribute value is refused', () => {
  assert.throws(() => tokens('<a\n t="1 < 2"/>'), refuses('malformed', 2, /</));
});

test('xmlTokens refuses as it goes, after yielding the tokens before the fault', () => {
  const seen = [];
  assert.throws(() => {
    for (const token of xmlTokens('<a><b>1</b><c></a>')) seen.push(withoutStart(token));
  }, refuses('malformed', 1, /expected <\/c>/));

  assert.deepEqual(seen, [open('a'), open('b'), text('1'), close('b'), open('c')]);
});

test('parseXml builds the root element with its attributes and children, adjacent text joined', () => {
  const root = parseXml('<?xml version="1.0"?>\n<x:sst count="2"><x:si><x:t>Item</x:t></x:si><x:si>a<![CDATA[b]]>c</x:si></x:sst>');

  assert.deepEqual(root, {
    name: 'sst', prefix: 'x', attributes: new Map([['count', '2']]), children: [
      { name: 'si', prefix: 'x', attributes: new Map(), children: [{ name: 't', prefix: 'x', attributes: new Map(), children: ['Item'] }] },
      { name: 'si', prefix: 'x', attributes: new Map(), children: ['abc'] },
    ],
  });
});

test('textOf joins the text of an element\'s descendants in document order', () => {
  const root = parseXml('<si><r><t>Pet </t></r><r><t xml:space="preserve">food </t><b/></r>samples</si>');

  assert.equal(textOf(root), 'Pet food samples');
  assert.equal(textOf(root.children[1]), 'food ');
});

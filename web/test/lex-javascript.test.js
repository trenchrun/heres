import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { javascriptLiterals } from '../js/lex-javascript.js';
import { wholeSides } from '../js/prose-diff.js';
import { loadFixtures } from './helpers.js';

const parts = (text, options) => javascriptLiterals(text, options).map((literal) => literal.parts);
const kinds = (text, options) => javascriptLiterals(text, options).map((literal) => [literal.kind, literal.parts]);
const only = (text, options) => {
  const literals = javascriptLiterals(text, options);
  assert.equal(literals.length, 1, `one literal in ${text}, not ${JSON.stringify(literals)}`);
  return literals[0];
};
const JSX = { jsx: true };
const TSX = { jsx: true, typescript: true };
const TS = { typescript: true };

test('strings decode each escape', () => {
  assert.deepEqual(only(String.raw`x = "a\nb\rc\td\be\ff\vg\0h\x41\u0042\u{1F600}"`).parts, ['a\nb\rc\td\be\ff\vg\0hAB😀']);
});

test('a backslash before a line break removes both, and an unknown escape keeps its character', () => {
  assert.deepEqual(parts("x = 'one \\\ntwo'"), [['one two']]);
  assert.deepEqual(only(String.raw`x = '\q\'\\\"'`).parts, ['q\'\\"']);
  assert.deepEqual(only(String.raw`x = "\x4"`).parts, ['x4']);
});

test('a string spans its quotes', () => {
  const literal = only('x = "hi";');
  assert.deepEqual([literal.kind, literal.start, literal.end], ['string', 4, 8]);
});

test('templates hold their text and each expression\'s source', () => {
  assert.deepEqual(kinds('x = `Hi ${ user.name }!\nBye`'), [['template', ['Hi ', { expression: 'user.name' }, '!\nBye']]]);
});

test('a nested template and the literals inside an expression follow their template', () => {
  assert.deepEqual(kinds('x = `a ${`b ${c}`} d`'), [
    ['template', ['a ', { expression: '`b ${c}`' }, ' d']],
    ['template', ['b ', { expression: 'c' }]],
  ]);
  const [template, inner] = javascriptLiterals('x = `Total: ${format("Sum", { a: "}" })}`');
  assert.deepEqual(template.parts, ['Total: ', { expression: 'format("Sum", { a: "}" })' }]);
  assert.deepEqual([inner.parts, inner.callee], [['Sum'], 'format']);
});

test('a template right after an identifier, ) or ] is tagged, and after a keyword is not', () => {
  assert.deepEqual(javascriptLiterals('css`a`; styled.div`b`; f()`c`; a[0]`d`; return `e`').map((literal) => literal.kind), [
    'tagged', 'tagged', 'tagged', 'tagged', 'template',
  ]);
});

test('a slash after an operand divides', () => {
  assert.deepEqual(parts('x = a / "b" / c'), [['b']]);
  assert.deepEqual(parts('x = (a) / "b" / c[0] / "d" / 2'), [['b'], ['d']]);
});

test('a slash where an operand starts begins a regular expression, which is skipped', () => {
  assert.deepEqual(parts('x = /"/g; y = "text"'), [['text']]);
  assert.deepEqual(parts('return /"/.test(s) ? "Yes" : "No"'), [['Yes'], ['No']]);
  assert.deepEqual(parts('x = /[/"]\\//; y = "ok"'), [['ok']]);
  assert.deepEqual(parts('if (/\'/.test(s)) f("z")'), [['z']]);
});

test('comments and a hashbang are skipped', () => {
  assert.deepEqual(parts('#!/usr/bin/env node "no"\n// "no"\n/* "no"\n "no" */ x = "yes" // "no"'), [['yes']]);
});

test('JSX text follows JSX\'s whitespace rule', () => {
  assert.deepEqual(kinds('x = <p>\n  Hello\n    world  \n\n  again\n</p>', JSX), [['jsxText', ['Hello world again']]]);
  const literal = only('x = <p>  Hi there  </p>', JSX);
  assert.deepEqual([literal.start, literal.end], [9, 17]);
});

test('inline elements join one text, and other elements split it', () => {
  assert.deepEqual(parts('<p>Hello <b>there</b>, <a href="/x">welcome</a></p>', JSX), [['Hello there, welcome'], ['/x']]);
  assert.deepEqual(parts('<p>One<br/>Two</p>', JSX), [['One\nTwo']]);
  assert.deepEqual(parts('<p>Pick <Picker value={plan} /> for you<div>Inside</div>after</p>', JSX), [
    ['Pick'], ['for you'], ['Inside'], ['after'],
  ]);
});

test('an expression child is an expression part, and a string-literal child joins the text', () => {
  assert.deepEqual(kinds('<p>{count} pets{\' \'}covered{/* a comment */}</p>', JSX), [['jsxText', [{ expression: 'count' }, ' pets covered']]]);
  assert.deepEqual(kinds('<p>{ok ? "Yes" : "No"}</p>', JSX), [
    ['jsxText', [{ expression: 'ok ? "Yes" : "No"' }]],
    ['string', ['Yes']],
    ['string', ['No']],
  ]);
});

test('quoted attributes are named by their attribute, with entities decoded', () => {
  const literal = only('<img alt="Cats &amp; dogs &#38; &#x26;&nbsp;&copy;" />', JSX);
  assert.deepEqual([literal.kind, literal.parts, literal.name], ['jsxAttribute', ['Cats & dogs & &\u00a0&copy;'], 'alt']);
  assert.deepEqual(kinds('<p>Cats &amp; dogs &lt;3 &quot;&apos;</p>', JSX), [['jsxText', ['Cats & dogs <3 "\'']]]);
  const named = only('<p title={"Hi"} />', JSX);
  assert.deepEqual([named.kind, named.name], ['string', 'title']);
});

test('fragments hold text', () => {
  assert.deepEqual(kinds('x = <>Hello <></></>', JSX), [['jsxText', ['Hello']]]);
});

test('in TSX, a < before a name and , or extends starts a generic', () => {
  assert.deepEqual(kinds('const f = <T,>(x: T) => "a";', TSX), [['string', ['a']]]);
  assert.deepEqual(kinds('const f = <T extends U>(x: T) => "b";', TSX), [['string', ['b']]]);
  assert.deepEqual(kinds('const e = <T>Hi</T>;', TSX), [['jsxText', ['Hi']]]);
});

test('in TypeScript, < is never JSX', () => {
  assert.deepEqual(kinds('const f = <T>(x: T) => "c"; const g = <string>value;', TS), [['string', ['c']]]);
  assert.deepEqual(kinds('const e = <p>Hi</p>;'), []);
});

test('a literal\'s callee is the dotted name before its innermost open (', () => {
  const callees = (text, options) => javascriptLiterals(text, options).map((literal) => literal.callee);
  assert.deepEqual(callees('console.log("a"); a?.b.c("b"); new URL("c"); fn?.("d"); "e"; if ("f") {}'), [
    'console.log', 'a.b.c', 'URL', 'fn', null, null,
  ]);
  assert.deepEqual(callees('f(g("a")); f(() => { return "b" }); items[0].push("c"); import("d")'), ['g', 'f', 'push', 'import']);
  assert.deepEqual(callees('render(<p>Hi <b title="t">there</b></p>)', JSX), ['render', 'render']);
});

test('a literal\'s name is its key, assigned name or attribute', () => {
  const names = (text, options) => javascriptLiterals(text, options).map((literal) => literal.name);
  assert.deepEqual(names('x = { title: "a", "aria-label": "b", c: ok ? "c" : "d", e: t("e") }'), ['title', null, 'aria-label', 'c', 'c', null]);
  assert.deepEqual(names('el.title = "a"; msg += "b"; let s: string = "c"; f("d")'), ['title', 'msg', 's', null]);
  assert.deepEqual(names('<a href="a" aria-label="b">c</a>', JSX), ['href', 'aria-label', null]);
  assert.deepEqual(names('class A { label = "a"; } function f(title = "b") { return "c" }'), ['label', 'title', null]);
});

test('roles mark modules, keys, comparisons and cases', () => {
  const roles = (text) => javascriptLiterals(text).map((literal) => [literal.parts[0], literal.role]);
  assert.deepEqual(roles('import a from "m1"; import "m2"; export * from "m3"; require("m4"); import("m5"); load("v")'), [
    ['m1', 'module'], ['m2', 'module'], ['m3', 'module'], ['m4', 'module'], ['m5', 'module'], ['v', null],
  ]);
  assert.deepEqual(roles('x = { "k1": 1, a: "v1", "k2"?: 2 }; o["k3"]; o["a" + "v2"]; ["v3"]'), [
    ['k1', 'key'], ['v1', null], ['k2', 'key'], ['k3', 'key'], ['a', null], ['v2', null], ['v3', null],
  ]);
  assert.deepEqual(roles('a === "c1"; "c2" == a; a !== "c3"; a != "c4"; f = () => "v"'), [
    ['c1', 'compare'], ['c2', 'compare'], ['c3', 'compare'], ['c4', 'compare'], ['v', null],
  ]);
  assert.deepEqual(roles('switch (s) { case "s1": return "v"; }'), [['s1', 'case'], ['v', null]]);
});

test('an unterminated string ends at its line\'s end, and a template or regular expression too', () => {
  const [string, next] = javascriptLiterals('x = "abc\ny = "def"');
  assert.deepEqual([string.parts, string.end, next.parts], [['abc'], 8, ['def']]);
  const template = only('x = `abc ${a');
  assert.deepEqual([template.parts, template.end], [['abc ', { expression: 'a' }], 12]);
  assert.deepEqual(parts('x = /abc\ny = "d"'), [['d']]);
});

test('unbalanced JSX closes at the text\'s end', () => {
  assert.deepEqual(kinds('x = <div><p>Hello', JSX), [['jsxText', ['Hello']]]);
  assert.deepEqual(kinds('x = <img alt="Open', JSX), [['jsxAttribute', ['Open']]]);
});

test('deep nesting ends the literal without throwing', () => {
  assert.doesNotThrow(() => javascriptLiterals('x = `${'.repeat(5000)));
  assert.doesNotThrow(() => javascriptLiterals('x = <a>{'.repeat(5000), JSX));
  assert.doesNotThrow(() => javascriptLiterals('('.repeat(100_000) + ')'.repeat(3)));
  assert.doesNotThrow(() => javascriptLiterals('<a>'.repeat(5000), JSX));
});

test('every JavaScript and TypeScript side in the app set, cut at every 97th character, lexes without throwing', () => {
  const app = loadFixtures('app');
  const options = { js: JSX, ts: TS, tsx: TSX };
  let sides = 0;
  for (const { kind, params, reply } of app.requests) {
    const extension = params.path?.match(/\.(js|ts|tsx)$/)?.[1];
    if (kind !== 'fileDiff' || !params.full || extension === undefined) continue;
    const whole = wholeSides(findPatch(parsePatch(reply.data.diff), params.path));
    for (const { text } of [whole.old, whole.new]) {
      sides++;
      for (let cut = 0; cut <= text.length; cut += 97) {
        assert.doesNotThrow(() => javascriptLiterals(text.slice(0, cut), options[extension]), `${params.path} cut at ${cut}`);
      }
    }
  }
  assert.ok(sides >= 6, `the app set has ${sides} JavaScript and TypeScript sides`);
});

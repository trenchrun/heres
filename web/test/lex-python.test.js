import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { pythonLiterals } from '../js/lex-python.js';
import { wholeSides } from '../js/prose-diff.js';
import { loadFixtures } from './helpers.js';

const parts = (text) => pythonLiterals(text).map((literal) => literal.parts);
const kinds = (text) => pythonLiterals(text).map((literal) => [literal.kind, literal.parts]);
const only = (text) => {
  const literals = pythonLiterals(text);
  assert.equal(literals.length, 1, `one literal in ${text}, not ${JSON.stringify(literals)}`);
  return literals[0];
};

test('every prefix is read in any case', () => {
  const prefixes = ['r', 'u', 'R', 'U', 'f', 'F', 't', 'T', 'fr', 'Rf', 'rF', 'tr', 'RT', 'rt'];
  for (const prefix of prefixes) {
    const literal = only(`x = ${prefix}"Hi there"`);
    assert.deepEqual([literal.kind, literal.parts, literal.start], ['string', ['Hi there'], 4], prefix);
  }
  for (const prefix of ['b', 'B', 'rb', 'Rb', 'bR', 'BR']) assert.equal(only(`x = ${prefix}'Hi'`).kind, 'bytes', prefix);
});

test('strings decode each escape, and keep \\N{…} and unknown escapes as written', () => {
  assert.deepEqual(only(String.raw`x = "a\nb\rc\td\ae\bf\fg\vh\0i\101\x42\u0043\U0001F43E\\\'\""`).parts, ['a\nb\rc\td\x07e\bf\fg\vh\0iABC🐾\\\'"']);
  assert.deepEqual(only(String.raw`x = "\N{BULLET} \d \q"`).parts, [String.raw`\N{BULLET} \d \q`]);
  assert.deepEqual(only('x = "one \\\ntwo"').parts, ['one two']);
});

test('raw strings decode nothing, and an escaped quote stays inside them', () => {
  assert.deepEqual(only(String.raw`x = r"a\nb\"c"`).parts, [String.raw`a\nb\"c`]);
  assert.deepEqual(only(String.raw`x = r'templates\emails'`).parts, [String.raw`templates\emails`]);
});

test('triple-quoted strings span lines', () => {
  const literal = only("x = '''One\n'two'\nthree'''\ny = 1");
  assert.deepEqual([literal.parts, literal.start, literal.end], [["One\n'two'\nthree"], 4, 25]);
  assert.deepEqual(only('x = b"""a\n"b"\n"""').parts, ['a\n"b"\n']);
});

test('f-strings split out each replacement field\'s expression, with {{ and }} as braces', () => {
  assert.deepEqual(only('x = f"Hi {name}, {{literal}} {user.pet!r} costs {price:.2f}{x=}{ y = }{a != b}"').parts, [
    'Hi ', { expression: 'name' }, ', {literal} ', { expression: 'user.pet' }, ' costs ', { expression: 'price' }, { expression: 'x' },
    { expression: 'y' }, { expression: 'a != b' },
  ]);
  assert.deepEqual(only('x = f"{value:{width}.{precision}} left"').parts, [{ expression: 'value' }, ' left']);
  assert.deepEqual(pythonLiterals('x = f"{d[\'a\']:>10} {f(a, b)!s:^5}"')[0].parts.filter((part) => typeof part !== 'string'), [
    { expression: 'd[\'a\']' }, { expression: 'f(a, b)' },
  ]);
  assert.deepEqual(only('x = rf"\\d{n}"').parts, ['\\d', { expression: 'n' }]);
});

test('the literals inside a replacement field follow their string, same-quote nesting included', () => {
  const [outer, inner, other] = pythonLiterals('x = f"Total: {fmt("Sum", sep=", ")}!"');
  assert.deepEqual(outer.parts, ['Total: ', { expression: 'fmt("Sum", sep=", ")' }, '!']);
  assert.deepEqual([inner.parts, inner.callee, other.parts, other.name], [['Sum'], 'fmt', [', '], 'sep']);
  assert.deepEqual(kinds('x = f"{f"{"deep"}"}"'), [
    ['string', [{ expression: 'f"{"deep"}"' }]],
    ['string', [{ expression: '"deep"' }]],
    ['string', ['deep']],
  ]);
});

test('a string that is a whole logical line is a doc', () => {
  const text = [
    '"""Module docs."""',
    'class Pet:',
    '    """Class docs."""',
    '    def name(self):',
    '        \'\'\'Function docs.\'\'\'',
    '        "A string used as a comment"  # and a comment',
    '        x = 1; "after a semicolon"',
    '        return "Rex"',
  ].join('\n');
  assert.deepEqual(kinds(text), [
    ['doc', ['Module docs.']], ['doc', ['Class docs.']], ['doc', ['Function docs.']], ['doc', ['A string used as a comment']],
    ['doc', ['after a semicolon']], ['string', ['Rex']],
  ]);
  assert.deepEqual(kinds('if ok: "inline"\nf"a {b}"\n"before"; x = 1'), [['doc', ['inline']], ['doc', ['a ', { expression: 'b' }]], ['doc', ['before']]]);
});

test('an implicit concatenation is a doc as a statement, and strings as an argument', () => {
  assert.deepEqual(kinds('"One" \'two\' \\\n  f"three"\nx = 1'), [['doc', ['One']], ['doc', ['two']], ['doc', ['three']]]);
  assert.deepEqual(kinds('print("One "\n      "two")\n"three" + x'), [['string', ['One ']], ['string', ['two']], ['string', ['three']]]);
});

test('a literal\'s callee is the dotted name before its innermost open (', () => {
  const callees = (text) => pythonLiterals(text).map((literal) => literal.callee);
  assert.deepEqual(callees('logger.info("a"); print(_("b")); self.view.show(text="c"); f(g, "d")\n"e"'), ['logger.info', '_', 'self.view.show', 'f', null]);
  assert.deepEqual(callees('x = [f(y) for y in "ab"]; raise ValueError("c")'), [null, 'ValueError']);
});

test('keyword arguments, assignments and annotated assignments name their literal', () => {
  const names = (text) => pythonLiterals(text).map((literal) => literal.name);
  assert.deepEqual(names('send(to=a, subject="a", body = "b")\nSUBJECT = "c"\nself.title = "d"\nlabel: str = "e"\nf("f")'), [
    'subject', 'body', 'SUBJECT', 'title', 'label', null,
  ]);
  assert.deepEqual(names('def f(title: str = "a", *, hint="b"): return "c"\nif ok: msg = "d"\nx = "e" if ok else "f"\ny += "g"'), [
    'title', 'hint', null, 'msg', 'x', 'x', 'y',
  ]);
  assert.deepEqual(names('x = {"k": "v"}\ny = 1\n"z"'), [null, null, null]);
});

test('roles mark keys, comparisons and case patterns', () => {
  const roles = (text) => pythonLiterals(text).map((literal) => [literal.parts[0], literal.role]);
  assert.deepEqual(roles('x = {"k1": "v1", "k2": 2, "a" if b else "v2": 3}; s = {"v3", "v4"}; p["k3"]; p["v5" + a]; ["v6"]'), [
    ['k1', 'key'], ['v1', null], ['k2', 'key'], ['a', null], ['v2', null], ['v3', null], ['v4', null], ['k3', 'key'], ['v5', null], ['v6', null],
  ]);
  assert.deepEqual(roles('a == "c1"; "c2" != a; "c3" in a; a not in "c4"; a is "c5"; a is not "c6"; "c7" not in a; f("v")'), [
    ['c1', 'compare'], ['c2', 'compare'], ['c3', 'compare'], ['c4', 'compare'], ['c5', 'compare'], ['c6', 'compare'], ['c7', 'compare'],
    ['v', null],
  ]);
  assert.deepEqual(roles('match s:\n    case "s1" | "s2":\n        x = "v1"\n    case {"k": "s3"}: x = "v2"\ncase = "v3"'), [
    ['s1', 'case'], ['s2', 'case'], ['v1', null], ['k', 'case'], ['s3', 'case'], ['v2', null], ['v3', null],
  ]);
});

test('comments are skipped', () => {
  assert.deepEqual(parts('# "no"\nx = "yes"  # "no"'), [['yes']]);
});

test('an unterminated one-line string ends at its line\'s end, and a triple-quoted one at the text\'s end', () => {
  const [string, next] = pythonLiterals('x = "abc\ny = "def"');
  assert.deepEqual([string.parts, string.end, next.parts], [['abc'], 8, ['def']]);
  assert.deepEqual([only('x = """abc\ndef').parts, only('x = """abc\ndef').end], [['abc\ndef'], 14]);
  assert.deepEqual(parts('x = f"Hi {name\ny = "z"'), [['Hi ', { expression: 'name' }], ['z']]);
  assert.deepEqual(parts('x = f"Hi {name:>{w'), [['Hi ', { expression: 'name' }]]);
  assert.deepEqual(parts('x = f"""{a!r'), [[{ expression: 'a' }]]);
  assert.deepEqual(parts('x = r"abc\\'), [['abc\\']]);
  assert.deepEqual(parts('x = "abc\\'), [['abc\\']]);
});

test('deep nesting ends the literal without throwing', () => {
  assert.doesNotThrow(() => pythonLiterals('x = f"{f"'.repeat(5000)));
  assert.doesNotThrow(() => pythonLiterals('('.repeat(100_000) + ')'.repeat(3)));
});

test('every Python side in the app set, cut at every 97th character, lexes without throwing', () => {
  let sides = 0;
  for (const text of appSides(/\.py$/)) {
    sides++;
    for (let cut = 0; cut <= text.length; cut += 97) assert.doesNotThrow(() => pythonLiterals(text.slice(0, cut)), `cut at ${cut}`);
  }
  assert.ok(sides >= 4, `the app set has ${sides} Python sides`);
});

function appSides(pattern) {
  const sides = [];
  for (const { kind, params, reply } of loadFixtures('app').requests) {
    if (!['fileDiff', 'uncommittedDiff', 'untrackedDiff'].includes(kind) || !pattern.test(params.path ?? '')) continue;
    if (kind !== 'untrackedDiff' && !params.full) continue;
    const whole = wholeSides(findPatch(parsePatch(reply.data.diff), params.path));
    sides.push(whole.old.text, whole.new.text);
  }
  return sides;
}

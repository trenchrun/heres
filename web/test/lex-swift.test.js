import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { swiftLiterals } from '../js/lex-swift.js';
import { wholeSides } from '../js/prose-diff.js';
import { loadFixtures } from './helpers.js';

const parts = (text) => swiftLiterals(text).map((literal) => literal.parts);
const only = (text) => {
  const literals = swiftLiterals(text);
  assert.equal(literals.length, 1, `one literal in ${text}, not ${JSON.stringify(literals)}`);
  return literals[0];
};

test('strings decode each escape and \\u{…}, and keep unknown escapes as written', () => {
  const literal = only(String.raw`let x = "a\0b\\c\td\ne\rf\"g\'h\u{1F43E}\u{41} \q"`);
  assert.deepEqual([literal.kind, literal.parts, literal.start, literal.end], ['string', ['a\0b\\c\td\ne\rf"g\'h🐾A \\q'], 8, 50]);
});

test('interpolations hold their expression up to its first top-level comma', () => {
  assert.deepEqual(swiftLiterals('Text("Hi \\(user.name), renews \\(date, style: .date) for \\(f(a, b)) \\(x ? "a, b" : y)!")')[0].parts.slice(0, 6), [
    'Hi ', { expression: 'user.name' }, ', renews ', { expression: 'date' }, ' for ', { expression: 'f(a, b)' },
  ]);
  const [string, inner] = swiftLiterals('Text("Total: \\(format("Sum", in: (1, 2)))")');
  assert.deepEqual(string.parts, ['Total: ', { expression: 'format("Sum", in: (1, 2))' }]);
  assert.deepEqual([inner.parts, inner.callee], [['Sum'], 'format']);
  const [, label] = swiftLiterals('x = "\\(count, format: "Pets")"');
  assert.deepEqual([label.parts, label.name], [['Pets'], 'format']);
});

test('a multi-line string drops its delimiters\' line breaks and its closing delimiter\'s indentation', () => {
  const text = 'let terms = """\n    Cover renews.\n      Indented "quote"\n\n    You can cancel \\\n    any time.\n    Hi \\(name)\n    """\nlet y = 1';
  const literal = only(text);
  assert.deepEqual(literal.parts, ['Cover renews.\n  Indented "quote"\n\nYou can cancel any time.\nHi ', { expression: 'name' }]);
  assert.deepEqual([literal.start, literal.end], [12, text.indexOf('\nlet y')]);
  assert.deepEqual(only('x = """\r\n  a\r\n  b\r\n  """').parts, ['a\nb']);
});

test('raw strings escape and interpolate only with as many # as they have', () => {
  assert.deepEqual(only('x = #"Tap "Renew" \\n \\#n \\(a) \\#(pet.name)."#').parts, ['Tap "Renew" \\n \n \\(a) ', { expression: 'pet.name' }, '.']);
  assert.deepEqual(only('x = ##"a "# b \\#(c) \\##(d)"##').parts, ['a "# b \\#(c) ', { expression: 'd' }]);
  assert.deepEqual(only('x = #"""\n  One "\\#(a)"\n  """#').parts, ['One "', { expression: 'a' }, '"']);
});

test('block comments nest, and line comments end at their line', () => {
  assert.deepEqual(parts('/* outer /* "inner" */ "still a comment" */ x = "yes" // "no"\n"also"'), [['yes'], ['also']]);
});

test('regular expressions in #/…/# and #if lines are skipped, and a bare / divides', () => {
  assert.deepEqual(parts('let r = #/"(\\w+)"/#; let s = ##/a /# "b"/##; x = "c"'), [['c']]);
  assert.deepEqual(parts('#if os(iOS) && "x"\nlet a = "iOS"\n#else\nlet a = "Mac"\n#endif'), [['iOS'], ['Mac']]);
  assert.deepEqual(parts('let half = total / 2; let b = "Next" / "Back"'), [['Next'], ['Back']]);
});

test('a literal\'s callee is the dotted name before its innermost open (', () => {
  const callees = (text) => swiftLiterals(text).map((literal) => literal.callee);
  assert.deepEqual(callees('logger.debug("a"); Text("b").font(.headline); UserDefaults.standard.set(true, forKey: "c"); a?.b("d")'), [
    'logger.debug', 'Text', 'UserDefaults.standard.set', 'a.b',
  ]);
  assert.deepEqual(callees('VStack {\n  Button("a") { print("b") }\n}\n.alert("c", isPresented: $x) { Text("d") }\nlet e = "e"'), [
    'Button', 'print', 'alert', 'Text', null,
  ]);
});

test('argument labels and assignments name their literal', () => {
  const names = (text) => swiftLiterals(text).map((literal) => literal.name);
  assert.deepEqual(names('Image(systemName: "a"); f("b", comment: "c"); f(ok ? a : "d")'), ['systemName', null, 'comment', null]);
  assert.deepEqual(names('let title = "a"\nvar hint: String = "b"\nself.label = "c"\nvar body: String { "d" }\nreturn "e"'), [
    'title', 'hint', 'label', null, null,
  ]);
});

test('roles mark dictionary keys against a ternary, subscripts, comparisons and cases', () => {
  const roles = (text) => swiftLiterals(text).map((literal) => [literal.parts[0], literal.role]);
  assert.deepEqual(roles('let d = ["k1": "v1", "k2": ok ? "v2" : "v3", "k3": 1]; let e = [ok ? "v4" : "v5"]; let f = ["v6", "v7"]'), [
    ['k1', 'key'], ['v1', null], ['k2', 'key'], ['v2', null], ['v3', null], ['k3', 'key'], ['v4', null], ['v5', null], ['v6', null], ['v7', null],
  ]);
  assert.deepEqual(roles('d["k4"]; d?["k5"]; d!["k6"] ?? "v8"; d["v9" + x]'), [['k4', 'key'], ['k5', 'key'], ['k6', 'key'], ['v8', null], ['v9', null]]);
  assert.deepEqual(roles('a == "c1"; "c2" != a; "c3" ~= a; f("v")'), [['c1', 'compare'], ['c2', 'compare'], ['c3', 'compare'], ['v', null]]);
  const cases = [
    'switch s {', 'case "s1", "s2":', '  return "v1"', 'case let x where x == "s3": return "v2"', 'default: return "v3"', '}',
    'enum E: String {', '  case a = "s4"', '}',
  ].join('\n');
  assert.deepEqual(roles(cases), [
    ['s1', 'case'], ['s2', 'case'], ['v1', null], ['s3', 'case'], ['v2', null], ['v3', null], ['s4', 'case'],
  ]);
});

test('an unterminated literal ends at its line\'s end when one-line, else at the text\'s end', () => {
  const [string, next] = swiftLiterals('x = "abc\ny = "def"');
  assert.deepEqual([string.parts, string.end, next.parts], [['abc'], 8, ['def']]);
  assert.deepEqual(parts('x = "Hi \\(name\ny = "z"'), [['Hi ', { expression: 'name' }], ['z']]);
  assert.deepEqual(parts('x = """\n  abc\n  def'), [['  abc\n  def']]);
  assert.deepEqual(parts('x = #"abc"'), [['abc"']]);
  assert.deepEqual(parts('x = #/abc'), []);
  assert.deepEqual(parts('/* a /* b */ "c"'), []);
  assert.deepEqual(parts('x = "abc\\'), [['abc\\']]);
});

test('deep nesting ends the literal without throwing', () => {
  assert.doesNotThrow(() => swiftLiterals('x = "\\('.repeat(5000)));
  assert.doesNotThrow(() => swiftLiterals('('.repeat(100_000) + ')'.repeat(3)));
  assert.doesNotThrow(() => swiftLiterals('/*'.repeat(100_000)));
});

test('every Swift side in the app set, cut at every 97th character, lexes without throwing', () => {
  let sides = 0;
  for (const text of appSides(/\.swift$/)) {
    sides++;
    for (let cut = 0; cut <= text.length; cut += 97) assert.doesNotThrow(() => swiftLiterals(text.slice(0, cut)), `cut at ${cut}`);
  }
  assert.ok(sides >= 4, `the app set has ${sides} Swift sides`);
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

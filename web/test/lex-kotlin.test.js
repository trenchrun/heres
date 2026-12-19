import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { kotlinLiterals } from '../js/lex-kotlin.js';
import { wholeSides } from '../js/prose-diff.js';
import { loadFixtures } from './helpers.js';

const parts = (text) => kotlinLiterals(text).map((literal) => literal.parts);
const only = (text) => {
  const literals = kotlinLiterals(text);
  assert.equal(literals.length, 1, `one literal in ${text}, not ${JSON.stringify(literals)}`);
  return literals[0];
};

test('strings decode each escape, and keep unknown escapes as written', () => {
  const literal = only(String.raw`val x = "a\tb\bc\nd\re\'f\"g\\h\$i\u0041 \q"`);
  assert.deepEqual([literal.kind, literal.parts, literal.start, literal.end], ['string', ['a\tb\bc\nd\re\'f"g\\h$iA \\q'], 8, 44]);
});

test('$ before a name interpolates that name, and before anything else is a dollar', () => {
  assert.deepEqual(only('Text("$days days left, ${\'$\'}5, $ 6, $1 and $petName\'s cover$")').parts.filter((part) => typeof part !== 'string'), [
    { expression: 'days' }, { expression: '\'$\'' }, { expression: 'petName' },
  ]);
  assert.deepEqual(only('Text("Costs $ 5 or $10, $_a")').parts, ['Costs $ 5 or $10, ', { expression: '_a' }]);
});

test('${…} interpolates its text, with nested braces and strings', () => {
  const [string, inner] = kotlinLiterals('Text("You\'re on ${plans.first { it.id == "basic" }.name} now")');
  assert.deepEqual(string.parts, ['You\'re on ', { expression: 'plans.first { it.id == "basic" }.name' }, ' now']);
  assert.deepEqual([inner.parts, inner.role], [['basic'], 'compare']);
  assert.deepEqual(kotlinLiterals('x = "a ${"b ${"c"}"}"').map((literal) => literal.parts), [
    ['a ', { expression: '"b ${"c"}"' }], ['b ', { expression: '"c"' }], ['c'],
  ]);
});

test('raw strings keep their backslashes and still interpolate', () => {
  assert.deepEqual(only('val x = """C:\\new "$name" ${a.b}\n  next"""').parts, ['C:\\new "', { expression: 'name' }, '" ', { expression: 'a.b' }, '\n  next']);
  assert.deepEqual(only('val x = """"quoted""""').parts, ['"quoted"']);
});

test('trimIndent removes blank first and last lines and the smallest indentation', () => {
  const text = 'val terms = """\n    Cover renews every year.\n      Indented $name.\n\n    You can cancel.\n""".trimIndent()\nval y = 1';
  const literal = only(text);
  assert.deepEqual(literal.parts, ['Cover renews every year.\n  Indented ', { expression: 'name' }, '.\n\nYou can cancel.']);
  assert.deepEqual([literal.start, literal.end], [12, text.indexOf('.trimIndent')]);
  assert.deepEqual(only('x = """\n  a\n  b\n  """\n    .trimIndent()').parts, ['a\nb']);
});

test('trimMargin removes each line\'s margin, with the default or a custom prefix', () => {
  const text = 'x = """\n    |One\n    | two\n    not marked\n    """.trimMargin()';
  assert.deepEqual(only(text).parts, ['One\n two\n    not marked']);
  assert.deepEqual(kotlinLiterals('x = """\n  #One\n  #Two""".trimMargin("#")').map((literal) => literal.parts), [['One\nTwo'], ['#']]);
  assert.deepEqual(only('x = "  |a".trimMargin()').parts, ['  |a']);
});

test('character literals are skipped', () => {
  assert.deepEqual(parts('val q = \'"\'; val n = \'\\n\'; val u = \'\\u0022\'; val s = "Hi"'), [['Hi']]);
  assert.deepEqual(parts('val e = \'\\\'\'; val t = "Hi"'), [['Hi']]);
});

test('block comments nest, and line comments end at their line', () => {
  assert.deepEqual(parts('/* outer /* "inner" */ "still a comment" */ x = "yes" // "no"\n"also"'), [['yes'], ['also']]);
});

test('a literal\'s callee is the dotted name before its innermost open (', () => {
  const callees = (text) => kotlinLiterals(text).map((literal) => literal.callee);
  assert.deepEqual(callees('Log.d(TAG, "a"); Text(text = "b"); a?.b!!.c("c")\nBuilder(ctx, "d")\n  .setTitle("e")\nval f = "f"'), [
    'Log.d', 'Text', 'a.b.c', 'Builder', 'setTitle', null,
  ]);
  assert.deepEqual(callees('Button(onClick = { show("a") }) {\n  Text("b")\n}'), ['show', 'Text']);
});

test('named arguments and assignments name their literal', () => {
  const names = (text) => kotlinLiterals(text).map((literal) => literal.name);
  assert.deepEqual(names('Text(text = "a", style = s); f("b"); val title = "c"\nvar hint: String = "d"\nthis.label = "e"\nreturn "f"'), [
    'text', null, 'title', 'hint', 'label', null,
  ]);
  assert.deepEqual(names('fun f(title: String = "a") = "b"\nval label = if (ok) "c" else "d"'), ['title', null, 'label', 'label']);
});

test('roles mark subscripts, keys before to, comparisons and when conditions', () => {
  const roles = (text) => kotlinLiterals(text).map((literal) => [literal.parts[0], literal.role]);
  assert.deepEqual(roles('mapOf("k1" to "v1", "k2" to 2); m["k3"]; m!!["k4"]; listOf("v2"); m["v3" + a]'), [
    ['k1', 'key'], ['v1', null], ['k2', 'key'], ['k3', 'key'], ['k4', 'key'], ['v2', null], ['v3', null],
  ]);
  assert.deepEqual(roles('a == "c1"; "c2" != a; a === "c3"; "c4" !== a; f("v")'), [
    ['c1', 'compare'], ['c2', 'compare'], ['c3', 'compare'], ['c4', 'compare'], ['v', null],
  ]);
  const branches = [
    'when (s) {', '  "w1", "w2" -> "v1"', '  "w3" ->', '    "v2"', '  in setOf("w4") -> { show("v3") }', '  "w5" -> f("v4")', '  else -> "v5"', '}',
    'val x = "v6"',
  ].join('\n');
  assert.deepEqual(roles(branches), [
    ['w1', 'case'], ['w2', 'case'], ['v1', null], ['w3', 'case'], ['v2', null], ['w4', 'case'], ['v3', null], ['w5', 'case'], ['v4', null],
    ['v5', null], ['v6', null],
  ]);
});

test('an unterminated literal ends at its line\'s end when one-line, else at the text\'s end', () => {
  const [string, next] = kotlinLiterals('x = "abc\ny = "def"');
  assert.deepEqual([string.parts, string.end, next.parts], [['abc'], 8, ['def']]);
  assert.deepEqual(parts('x = "Hi ${name\ny = "z"'), [['Hi ', { expression: 'name' }], ['z']]);
  assert.deepEqual(parts('x = """abc\n  def'), [['abc\n  def']]);
  assert.deepEqual(parts('x = """${a'), [[{ expression: 'a' }]]);
  assert.deepEqual(parts('x = \'a'), []);
  assert.deepEqual(parts('/* a /* b */ "c"'), []);
  assert.deepEqual(parts('x = "abc\\'), [['abc\\']]);
});

test('deep nesting ends the literal without throwing', () => {
  assert.doesNotThrow(() => kotlinLiterals('x = "${'.repeat(5000)));
  assert.doesNotThrow(() => kotlinLiterals('('.repeat(100_000) + ')'.repeat(3)));
  assert.doesNotThrow(() => kotlinLiterals('/*'.repeat(100_000)));
});

test('every Kotlin side in the app set, cut at every 97th character, lexes without throwing', () => {
  let sides = 0;
  for (const text of appSides(/\.kts?$/)) {
    sides++;
    for (let cut = 0; cut <= text.length; cut += 97) assert.doesNotThrow(() => kotlinLiterals(text.slice(0, cut)), `cut at ${cut}`);
  }
  assert.ok(sides >= 6, `the app set has ${sides} Kotlin sides`);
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

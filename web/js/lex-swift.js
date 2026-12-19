/** @typedef {import('./lex-javascript.js').Literal} Literal */

const MAX_DEPTH = 1000;
const KEYWORDS = new Set([
  'associatedtype', 'class', 'deinit', 'enum', 'extension', 'fileprivate', 'func', 'import', 'init', 'inout', 'internal', 'let', 'operator',
  'private', 'precedencegroup', 'protocol', 'public', 'rethrows', 'static', 'struct', 'subscript', 'typealias', 'var', 'break', 'case', 'catch',
  'continue', 'default', 'defer', 'do', 'else', 'fallthrough', 'for', 'guard', 'if', 'in', 'repeat', 'return', 'throw', 'switch', 'where',
  'while', 'as', 'await', 'is', 'try', 'throws',
]);
// keywords inside an expression, which keep the name its literals are the value of
const EXPRESSION_KEYWORDS = new Set(['as', 'await', 'is', 'try']);
const ASSIGNMENTS = new Set(['=', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<=', '>>=']);
const COMPARISONS = new Set(['==', '!=', '~=']);
const SIMPLE_ESCAPES = { 0: '\0', '\\': '\\', t: '\t', n: '\n', r: '\r', '"': '"', "'": "'" };
const IDENTIFIER = /[\p{ID_Start}_$][\p{ID_Continue}$]*|`[^`\n\r]+`/uy;
const NUMBER = /(?:0[xob][\da-fA-F_]+(?:\.[\da-fA-F_]+)?(?:[pP][+-]?\d+)?|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)/y;
const PUNCTUATOR = /(?:===|!==|\.\.\.|\.\.<|<<=|>>=|==|!=|~=|<=|>=|&&|\|\||\?\?|->|\?\.|\+=|-=|\*=|\/=|%=|&=|\|=|\^=|<<|>>|[^])/y;
const DIRECTIVE = /#(?:if|elseif|else|endif)\b/y;
const CONTINUATION = /[ \t]*(?:\r\n|\n|\r)/y;
const SCALAR = /\{([\da-fA-F]{1,8})\}/y;
const LEAD = /[ \t]*/y;

/** A Swift file's literals in source order. */
export function swiftLiterals(text) {
  /** @type {Literal[]} */
  const literals = [];
  const stack = [level('top')];
  let pos = 0;
  let depth = 0;
  let stopped = false;
  let prev = null;
  let before = null;
  let chain = null;
  let caseLevel = -1;

  code(null);
  return literals.sort((a, b) => a.start - b.start);

  function level(open) {
    return { open, callee: null, name: null, typed: null, subscript: false };
  }

  function top() {
    return stack[stack.length - 1];
  }

  // lexes code to the text's end, or in an interpolation past the ) closing it, noting its first top-level comma
  function code(interpolation) {
    const base = stack.length;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (interpolation !== null && stack.length === base) {
        if (c === ')' || (interpolation.singleLine && (c === '\n' || c === '\r'))) {
          interpolation.end = pos;
          if (c === ')') pos++;
          return;
        }
        if (c === ',' && interpolation.comma === null) interpolation.comma = pos;
      }
      if (c === '\n' || c === '\r') {
        pos++;
        newline();
      } else if (c === ' ' || c === '\t' || c === '\f' || c === '\v') {
        pos++;
      } else if (c === '/' && text[pos + 1] === '/') {
        pos = lineEnd(pos);
      } else if (c === '/' && text[pos + 1] === '*') {
        blockComment();
      } else if (c === '"') {
        string(pos);
      } else if (c === '#') {
        hash();
      } else if (identifier()) {
        continue;
      } else if (c >= '0' && c <= '9') {
        NUMBER.lastIndex = pos;
        pos += NUMBER.exec(text)?.[0].length || 1;
        token('number', null);
      } else {
        punctuator(base);
      }
    }
    if (interpolation !== null) interpolation.end = pos;
  }

  // a raw string, a #/…/# regular expression, a skipped #if line, or a # before a name
  function hash() {
    let after = pos;
    while (text[after] === '#') after++;
    DIRECTIVE.lastIndex = pos;
    if (text[after] === '"') {
      string(pos);
    } else if (text[after] === '/') {
      regex(after - pos);
    } else if (DIRECTIVE.test(text)) {
      pos = lineEnd(pos);
      prev = null;
    } else {
      pos = after;
    }
  }

  function identifier() {
    IDENTIFIER.lastIndex = pos;
    const match = IDENTIFIER.exec(text)?.[0];
    if (match === undefined) return false;
    pos += match.length;
    if (KEYWORDS.has(match)) {
      if (!EXPRESSION_KEYWORDS.has(match)) Object.assign(top(), { name: null, typed: null });
      if (match === 'case') caseLevel = stack.length;
      token('keyword', match);
    } else {
      const word = match.startsWith('`') ? match.slice(1, -1) : match;
      const extended = chain !== null && prev?.type === 'punct' && (prev.value === '.' || prev.value === '?.');
      token('ident', word);
      chain = extended ? [...chain, word] : [word];
    }
    return true;
  }

  function punctuator(base) {
    PUNCTUATOR.lastIndex = pos;
    const value = PUNCTUATOR.exec(text)[0];
    pos += value.length;
    const current = top();
    if (value === '(' || value === '[' || value === '{') {
      const callee = value === '(' && chain !== null && prev?.type === 'ident' ? chain.join('.') : null;
      if (value === '{' && caseLevel === stack.length) caseLevel = -1;
      stack.push({ ...level(value), callee, subscript: value === '[' && (endsOperand() || postfix()) });
    } else if (value === ')' || value === ']' || value === '}') {
      const open = value === ')' ? '(' : value === ']' ? '[' : '{';
      for (let at = stack.length - 1; at >= base; at--) {
        if (stack[at].open !== open) continue;
        stack.length = at;
        if (caseLevel > at) caseLevel = -1;
        break;
      }
    } else if (ASSIGNMENTS.has(value)) {
      current.name = current.typed ?? (prev?.type === 'ident' ? prev.value : null);
      current.typed = null;
    } else if (value === ',' || value === ';') {
      current.name = null;
      current.typed = null;
    } else if (value === ':') {
      colon(current);
    }
    token('punct', value);
  }

  // an argument label names a call's argument; a name before a type names what's assigned to it; a case's pattern ends
  function colon(current) {
    if (caseLevel === stack.length) caseLevel = -1;
    if (prev?.type !== 'ident') return;
    if (current.open === '(' || current.open === '\\(') {
      if (before?.type === 'punct' && (before.value === '(' || before.value === ',')) current.name = current.typed = prev.value;
    } else if (current.open !== '[') {
      current.typed = prev.value;
    }
  }

  function newline() {
    if (!endsStatement()) return;
    const current = top();
    if (current.open === 'top' || current.open === '{') Object.assign(current, { name: null, typed: null });
    if (caseLevel === stack.length) caseLevel = -1;
  }

  function token(type, value) {
    if (type !== 'ident' && !(type === 'punct' && (value === '.' || value === '?.'))) chain = null;
    before = prev;
    prev = { type, value };
  }

  function endsOperand() {
    if (prev === null) return false;
    if (prev.type === 'punct') return prev.value === ')' || prev.value === ']';
    return prev.type !== 'keyword';
  }

  function endsStatement() {
    return endsOperand() || prev?.value === '}';
  }

  // a ? or ! right after an operand, before the [ just read
  function postfix() {
    const mark = text[pos - 2];
    return (mark === '?' || mark === '!') && prev?.value === mark && !/\s/.test(text[pos - 3] ?? ' ');
  }

  function calleeOf() {
    for (let at = stack.length - 1; at >= 0; at--) if (stack[at].open === '(') return stack[at].callee;
    return null;
  }

  function roleOf(previous, current, end) {
    if (caseLevel >= 0) return 'case';
    const next = text.slice(skipTrivia(end), skipTrivia(end) + 2);
    if ((previous?.type === 'punct' && COMPARISONS.has(previous.value)) || COMPARISONS.has(next)) return 'compare';
    if (current.open !== '[') return null;
    const entryStart = previous?.type === 'punct' && (previous.value === '[' || previous.value === ',');
    if (entryStart && !current.subscript && next[0] === ':') return 'key';
    if (current.subscript && previous?.value === '[' && next[0] === ']') return 'key';
    return null;
  }

  function string(start) {
    let hashes = 0;
    while (text[pos] === '#') {
      hashes++;
      pos++;
    }
    const multi = text.startsWith('"""', pos);
    pos += multi ? 3 : 1;
    const close = (multi ? '"""' : '"') + '#'.repeat(hashes);
    const mark = `\\${'#'.repeat(hashes)}`;
    const [previous, current] = [prev, top()];
    const literal = { kind: 'string', parts: [], start, end: start, callee: calleeOf(), name: current.name, role: null };
    literals.push(literal);
    const lines = [{ lead: '', parts: [], joins: false }];
    let closed = false;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (text.startsWith(close, pos)) {
        pos += close.length;
        closed = true;
        break;
      }
      if (c === '\n' || c === '\r') {
        if (!multi) break;
        pos += text.startsWith('\r\n', pos) ? 2 : 1;
        lines.push(newLine());
      } else if (text.startsWith(mark, pos)) {
        escape(lines, mark, multi);
      } else {
        append(lines.at(-1).parts, c);
        pos++;
      }
    }
    literal.parts = multi ? multiline(lines, closed) : lines[0].parts;
    literal.end = pos;
    literal.role = roleOf(previous, current, pos);
    if (literal.role === 'key') literal.name = null;
    token('literal', null);
  }

  function newLine() {
    LEAD.lastIndex = pos;
    const lead = LEAD.exec(text)[0];
    pos += lead.length;
    return { lead, parts: [], joins: false };
  }

  function escape(lines, mark, multi) {
    const line = lines.at(-1);
    const after = pos + mark.length;
    const c = text[after];
    CONTINUATION.lastIndex = after;
    const continuation = multi ? CONTINUATION.exec(text) : null;
    if (c === '(') {
      pos = after + 1;
      nested(() => line.parts.push({ expression: interpolation(!multi) }));
    } else if (continuation !== null) {
      line.joins = true;
      pos = after + continuation[0].length;
      lines.push(newLine());
    } else if (c in SIMPLE_ESCAPES) {
      append(line.parts, SIMPLE_ESCAPES[c]);
      pos = after + 1;
    } else if (c === 'u' && scalar(after + 1, line)) {
      return;
    } else {
      const known = c !== undefined && c !== '\n' && c !== '\r';
      append(line.parts, known ? mark + c : mark);
      pos = known ? after + 1 : after;
    }
  }

  function scalar(from, line) {
    SCALAR.lastIndex = from;
    const match = SCALAR.exec(text);
    if (match === null || parseInt(match[1], 16) > 0x10ffff) return false;
    append(line.parts, String.fromCodePoint(parseInt(match[1], 16)));
    pos = from + match[0].length;
    return true;
  }

  // lexes an interpolation from after its (, past its ); returns its expression up to its first top-level comma
  function interpolation(singleLine) {
    const saved = { prev, before, chain };
    stack.push(level('\\('));
    prev = { type: 'punct', value: '(' };
    before = null;
    chain = null;
    const state = { singleLine, comma: null, end: pos };
    const from = pos;
    code(state);
    stack.length--;
    ({ prev, before, chain } = saved);
    return text.slice(from, state.comma ?? state.end).trim();
  }

  // a multi-line string's lines without the line breaks after its opening and before its closing delimiter, nor that delimiter's indentation
  function multiline(lines, closed) {
    const last = lines.at(-1);
    const closing = closed && lines.length > 1 && last.parts.length === 0;
    const indent = closing ? last.lead : '';
    const opening = lines[0].parts.every((part) => typeof part === 'string' && part.trim() === '');
    const content = lines.slice(opening && lines.length > 1 ? 1 : 0, closing ? -1 : lines.length);
    const parts = [];
    content.forEach((line, index) => {
      let shared = 0;
      while (shared < line.lead.length && line.lead[shared] === indent[shared]) shared++;
      append(parts, line.lead.slice(shared));
      for (const part of line.parts) {
        if (typeof part === 'string') append(parts, part);
        else parts.push(part);
      }
      if (index < content.length - 1 && !line.joins) append(parts, '\n');
    });
    return parts;
  }

  function regex(hashes) {
    const close = `/${'#'.repeat(hashes)}`;
    pos += hashes + 1;
    while (pos < text.length && !text.startsWith(close, pos)) pos += text[pos] === '\\' ? 2 : 1;
    pos = Math.min(text.length, pos + close.length);
    token('literal', null);
  }

  function blockComment() {
    let nesting = 0;
    while (pos < text.length) {
      if (text.startsWith('/*', pos)) {
        nesting++;
        pos += 2;
      } else if (text.startsWith('*/', pos)) {
        pos += 2;
        if (--nesting === 0) return;
      } else {
        pos++;
      }
    }
  }

  function nested(lex) {
    if (depth >= MAX_DEPTH) {
      stopped = true;
      return;
    }
    depth++;
    lex();
    depth--;
  }

  function skipTrivia(from) {
    let at = from;
    while (at < text.length && /\s/.test(text[at])) at++;
    return at;
  }

  function lineEnd(from) {
    const end = text.slice(from).search(/[\n\r]/);
    return end < 0 ? text.length : from + end;
  }
}

function append(parts, value) {
  if (value === '') return;
  if (typeof parts.at(-1) === 'string') parts[parts.length - 1] += value;
  else parts.push(value);
}

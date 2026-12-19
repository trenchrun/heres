/** @typedef {import('./lex-javascript.js').Literal} Literal */

const MAX_DEPTH = 1000;
const KEYWORDS = new Set([
  'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue', 'def', 'del', 'elif', 'else', 'except', 'finally', 'for', 'from',
  'global', 'if', 'import', 'in', 'is', 'lambda', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'try', 'while', 'with', 'yield',
]);
// keywords starting a statement whose : ends its header
const COMPOUND = new Set(['async', 'class', 'def', 'elif', 'else', 'except', 'finally', 'for', 'if', 'try', 'while', 'with', 'case']);
const PREFIXES = new Set(['r', 'u', 'b', 'f', 't', 'rb', 'br', 'fr', 'rf', 'tr', 'rt']);
const ASSIGNMENTS = new Set(['=', '+=', '-=', '*=', '/=', '//=', '%=', '**=', '@=', '&=', '|=', '^=', '<<=', '>>=']);
const SIMPLE_ESCAPES = { n: '\n', r: '\r', t: '\t', a: '\x07', b: '\b', f: '\f', v: '\v', '\\': '\\', "'": "'", '"': '"' };
const IDENTIFIER = /[\p{ID_Start}_][\p{ID_Continue}]*/uy;
const NUMBER = /(?:0[xXoObB][\da-fA-F_]+|(?:\d[\d_]*\.?[\d_]*|\.\d[\d_]*)(?:[eE][+-]?\d[\d_]*)?)[jJ]?/y;
const PUNCTUATOR = /(?:\*\*=|\/\/=|>>=|<<=|->|:=|==|!=|<=|>=|\*\*|\/\/|<<|>>|\+=|-=|\*=|\/=|%=|@=|&=|\|=|\^=|[^])/y;
const COMPARED_BY_NEXT = /^(?:==|!=|in\b|is\b|not\s+in\b)/;
const CASE_FOLLOWER = /[ \t]*(?:$|[=.:,);\r\n])/y;
const HEX = { x: /^[\da-fA-F]{2}$/, u: /^[\da-fA-F]{4}$/, U: /^[\da-fA-F]{8}$/ };

/** A Python file's literals in source order. */
export function pythonLiterals(text) {
  /** @type {Literal[]} */
  const literals = [];
  const stack = [level('top')];
  let pos = 0;
  let depth = 0;
  let fields = 0;
  let stopped = false;
  let prev = null;
  let before = null;
  let chain = null;
  let lineStart = true;
  let lineKeyword = null;
  let caseLevel = -1;
  let statement = null;

  code(null);
  endStatement();
  return literals.sort((a, b) => a.start - b.start);

  function level(open, extra = {}) {
    return { open, callee: null, name: null, typed: null, subscript: false, ...extra };
  }

  function top() {
    return stack[stack.length - 1];
  }

  // lexes code to the text's end, or in a replacement field up to its first top-level }, ! or :
  function code(field) {
    const base = stack.length;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (field !== null && stack.length === base && (c === '}' || c === ':' || (c === '!' && text[pos + 1] !== '='))) break;
      if (c === '\n' || c === '\r') {
        if (field?.singleLine) break;
        pos += c === '\r' && text[pos + 1] === '\n' ? 2 : 1;
        if (field === null && stack.length === 1) endLine();
      } else if (c === ' ' || c === '\t' || c === '\f') {
        pos++;
      } else if (c === '\\' && (text[pos + 1] === '\n' || text[pos + 1] === '\r')) {
        pos += text.startsWith('\r\n', pos + 1) ? 3 : 2;
      } else if (c === '#') {
        if (field === null) endStatement();
        pos = lineEnd(pos);
      } else if (c === '"' || c === "'") {
        string(pos, '');
      } else if (identifier()) {
        continue;
      } else if ((c >= '0' && c <= '9') || (c === '.' && text[pos + 1] >= '0' && text[pos + 1] <= '9')) {
        NUMBER.lastIndex = pos;
        pos += NUMBER.exec(text)?.[0].length || 1;
        token('number', null);
      } else {
        punctuator(base);
      }
    }
    stack.length = base;
  }

  function identifier() {
    IDENTIFIER.lastIndex = pos;
    const word = IDENTIFIER.exec(text)?.[0];
    if (word === undefined) return false;
    const start = pos;
    pos += word.length;
    if ((text[pos] === '"' || text[pos] === "'") && PREFIXES.has(word.toLowerCase())) {
      string(start, word.toLowerCase());
    } else if (KEYWORDS.has(word) || (word === 'case' && lineStart && fields === 0 && !follows(CASE_FOLLOWER))) {
      if (lineStart) lineKeyword = word;
      if (word === 'case') caseLevel = stack.length;
      token('keyword', word);
    } else {
      const extended = chain !== null && prev?.type === 'punct' && prev.value === '.';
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
      stack.push(level(value, { callee, subscript: value === '[' && endsOperand() }));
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
    } else if (value === ',') {
      current.name = null;
      current.typed = null;
    } else if (value === ';' && stack.length === 1 && fields === 0) {
      endStatement();
      token('punct', value);
      endLine();
      return;
    } else if (value === ':' && colon(current)) {
      return;
    }
    token('punct', value);
  }

  // ends a case pattern or a compound statement's header, where a new statement starts; true when it took the : as that token
  function colon(current) {
    if (caseLevel === stack.length) caseLevel = -1;
    if (current.open === 'top' && fields === 0 && COMPOUND.has(lineKeyword)) {
      Object.assign(current, { name: null, typed: null });
      lineKeyword = null;
      token('punct', ':');
      lineStart = true;
      return true;
    }
    if ((current.open === 'top' || current.open === '(') && prev?.type === 'ident') current.typed = prev.value;
    return false;
  }

  function token(type, value) {
    if (fields === 0 && type !== 'literal') statement = null;
    if (type !== 'ident' && !(type === 'punct' && value === '.')) chain = null;
    lineStart = false;
    before = prev;
    prev = { type, value };
  }

  function endLine() {
    endStatement();
    Object.assign(stack[0], { name: null, typed: null });
    lineStart = true;
    lineKeyword = null;
    caseLevel = -1;
    chain = null;
    prev = null;
    before = null;
  }

  function endStatement() {
    if (statement !== null && prev?.type === 'literal') for (const literal of statement) literal.kind = 'doc';
    statement = null;
  }

  function endsOperand() {
    if (prev === null) return false;
    if (prev.type === 'punct') return prev.value === ')' || prev.value === ']' || prev.value === '}';
    return prev.type !== 'keyword';
  }

  function calleeOf() {
    for (let at = stack.length - 1; at >= 0; at--) if (stack[at].open === '(') return stack[at].callee;
    return null;
  }

  function roleOf(previous, earlier, current, end) {
    if (caseLevel >= 0) return 'case';
    const next = text.slice(skipSpace(end), skipSpace(end) + 8);
    const compares = previous?.type === 'punct' ? previous.value === '==' || previous.value === '!=' : previous?.value === 'in' || previous?.value === 'is';
    const negated = previous?.value === 'not' && earlier?.value === 'is';
    if (compares || negated || COMPARED_BY_NEXT.test(next)) return 'compare';
    const entryStart = previous?.type === 'punct' && (previous.value === '{' || previous.value === ',');
    if (current.open === '{' && entryStart && next[0] === ':' && next[1] !== '=') return 'key';
    if (current.open === '[' && current.subscript && previous?.value === '[' && next[0] === ']') return 'key';
    return null;
  }

  function string(start, prefix) {
    const [raw, formatted] = [prefix.includes('r'), prefix.includes('f') || prefix.includes('t')];
    const quote = text[pos];
    const triple = text.startsWith(quote.repeat(3), pos);
    const [previous, earlier, current] = [prev, before, top()];
    const literal = { kind: prefix.includes('b') ? 'bytes' : 'string', parts: [], start, end: start, callee: calleeOf(), name: current.name, role: null };
    literals.push(literal);
    if (fields === 0) {
      if (lineStart) statement = [literal];
      else if (statement !== null && previous?.type === 'literal') statement.push(literal);
      else statement = null;
    }
    lineStart = false;
    let value = '';
    pos += triple ? 3 : 1;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (c === quote && (!triple || text.startsWith(quote.repeat(3), pos))) {
        pos += triple ? 3 : 1;
        break;
      }
      if (!triple && (c === '\n' || c === '\r')) break;
      if (c === '\\') {
        value += raw ? rawEscape() : escape();
      } else if (formatted && (c === '{' || c === '}') && text[pos + 1] === c) {
        value += c;
        pos += 2;
      } else if (formatted && c === '{') {
        if (value !== '') literal.parts.push(value);
        value = '';
        pos++;
        nested(() => literal.parts.push({ expression: field({ singleLine: !triple, quote, triple }) }));
      } else if (c === '\r') {
        value += '\n';
        pos += text[pos + 1] === '\n' ? 2 : 1;
      } else {
        value += c;
        pos++;
      }
    }
    if (value !== '') literal.parts.push(value);
    literal.end = pos;
    literal.role = roleOf(previous, earlier, current, pos);
    if (literal.role === 'key') literal.name = null;
    token('literal', null);
  }

  // lexes a replacement field from after its {, past its }; returns its expression's source
  function field(context) {
    const saved = { prev, before, chain };
    stack.push(level('field'));
    fields++;
    const from = pos;
    code(context);
    let expression = text.slice(from, pos).trim();
    if (expression.endsWith('=') && !/[=!<>]=$/.test(expression)) expression = expression.slice(0, -1).trimEnd();
    if (text[pos] === '!') {
      pos++;
      IDENTIFIER.lastIndex = pos;
      pos += IDENTIFIER.exec(text)?.[0].length ?? 0;
    }
    if (text[pos] === ':') {
      pos++;
      spec(context);
    }
    if (text[pos] === '}') pos++;
    fields--;
    stack.length--;
    ({ prev, before, chain } = saved);
    return expression;
  }

  // skips a format spec up to its field's }, lexing the fields nested in it
  function spec(context) {
    const close = context.triple ? context.quote.repeat(3) : context.quote;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (c === '}' || text.startsWith(close, pos) || (context.singleLine && (c === '\n' || c === '\r'))) return;
      pos++;
      if (c === '{') nested(() => field(context));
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

  function escape() {
    const c = text[pos + 1];
    if (c === undefined) {
      pos++;
      return '\\';
    }
    if (c === '\n' || c === '\r') {
      pos += text.startsWith('\r\n', pos + 1) ? 3 : 2;
      return '';
    }
    if (c in SIMPLE_ESCAPES) {
      pos += 2;
      return SIMPLE_ESCAPES[c];
    }
    const octal = /^[0-7]{1,3}/.exec(text.slice(pos + 1, pos + 4));
    if (octal !== null) {
      pos += 1 + octal[0].length;
      return String.fromCharCode(parseInt(octal[0], 8));
    }
    const digits = { x: 2, u: 4, U: 8 }[c];
    const hex = text.slice(pos + 2, pos + 2 + digits);
    if (digits !== undefined && HEX[c].test(hex) && parseInt(hex, 16) <= 0x10ffff) {
      pos += 2 + digits;
      return String.fromCodePoint(parseInt(hex, 16));
    }
    if (c === 'N' && text[pos + 2] === '{') {
      const close = text.indexOf('}', pos);
      const end = close < 0 || /[\n\r]/.test(text.slice(pos, close)) ? pos + 2 : close + 1;
      const written = text.slice(pos, end);
      pos = end;
      return written;
    }
    pos += 2;
    return `\\${c}`;
  }

  // a raw string keeps its backslashes; one before a quote, a backslash or a line break keeps that character in the string
  function rawEscape() {
    const c = text[pos + 1];
    if (c === undefined || !(c === '"' || c === "'" || c === '\\' || c === '\n' || c === '\r')) {
      pos++;
      return '\\';
    }
    const length = text.startsWith('\r\n', pos + 1) ? 3 : 2;
    const written = text.slice(pos, pos + length);
    pos += length;
    return written.replace(/\r\n?/, '\n');
  }

  function follows(pattern) {
    pattern.lastIndex = pos;
    return pattern.test(text);
  }

  function skipSpace(from) {
    let at = from;
    while (at < text.length && /\s/.test(text[at])) at++;
    return at;
  }

  function lineEnd(from) {
    const end = text.slice(from).search(/[\n\r]/);
    return end < 0 ? text.length : from + end;
  }
}

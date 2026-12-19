/** @typedef {import('./lex-javascript.js').Literal} Literal */

const MAX_DEPTH = 1000;
const KEYWORDS = new Set([
  'as', 'break', 'class', 'continue', 'do', 'else', 'for', 'fun', 'if', 'import', 'in', 'interface', 'is', 'object', 'package', 'return',
  'throw', 'try', 'typealias', 'typeof', 'val', 'var', 'when', 'while',
]);
// keywords inside an expression, which keep the name its literals are the value of
const EXPRESSION_KEYWORDS = new Set(['as', 'else', 'if', 'in', 'is', 'try', 'when']);
const ASSIGNMENTS = new Set(['=', '+=', '-=', '*=', '/=', '%=']);
const COMPARISONS = new Set(['==', '!=', '===', '!==']);
const SIMPLE_ESCAPES = { t: '\t', b: '\b', n: '\n', r: '\r', "'": "'", '"': '"', '\\': '\\', $: '$' };
const IDENTIFIER = /[\p{L}_][\p{L}\p{Nd}_]*|`[^`\n\r]+`/uy;
const TEMPLATE_NAME = /[\p{L}_][\p{L}\p{Nd}_]*/uy;
const NUMBER = /(?:0[xXbB][\da-fA-F_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)[fFL]?[uU]?L?/y;
const PUNCTUATOR = /(?:===|!==|==|!=|->|\?\.|\?:|!!|\.\.<|\.\.|::|\+=|-=|\*=|\/=|%=|&&|\|\||<=|>=|\+\+|--|[^])/y;
const TRIM = /\s*\.\s*(trimIndent|trimMargin)\s*\(\s*(?:"((?:[^"\\\n\r$]|\\.)*)"\s*)?\)/y;
const INFIX_TO = /^to(?![\p{L}\p{Nd}_])/u;

/** A Kotlin file's literals in source order. */
export function kotlinLiterals(text) {
  /** @type {Literal[]} */
  const literals = [];
  const stack = [level('top')];
  let pos = 0;
  let depth = 0;
  let stopped = false;
  let prev = null;
  let chain = null;

  code(null);
  return literals.sort((a, b) => a.start - b.start);

  function level(open) {
    return { open, callee: null, name: null, typed: null, subscript: false, when: false, opensWhen: false, condition: false };
  }

  function top() {
    return stack[stack.length - 1];
  }

  // lexes code to the text's end, or in an interpolation past the } closing it
  function code(interpolation) {
    const base = stack.length;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (interpolation !== null && stack.length === base && (c === '}' || (interpolation.singleLine && (c === '\n' || c === '\r')))) {
        interpolation.end = pos;
        if (c === '}') pos++;
        return;
      }
      if (c === '\n' || c === '\r') {
        pos++;
        endStatement();
      } else if (c === ' ' || c === '\t' || c === '\f') {
        pos++;
      } else if (c === '/' && text[pos + 1] === '/') {
        pos = lineEnd(pos);
      } else if (c === '/' && text[pos + 1] === '*') {
        blockComment();
      } else if (c === '"') {
        string();
      } else if (c === "'") {
        character();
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

  function identifier() {
    IDENTIFIER.lastIndex = pos;
    const match = IDENTIFIER.exec(text)?.[0];
    if (match === undefined) return false;
    pos += match.length;
    if (KEYWORDS.has(match)) {
      if (!EXPRESSION_KEYWORDS.has(match)) Object.assign(top(), { name: null, typed: null });
      if (match === 'when') top().opensWhen = true;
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
      const when = value === '{' && current.opensWhen;
      if (value === '{') current.opensWhen = false;
      stack.push({ ...level(value), callee, subscript: value === '[' && endsOperand(), when, condition: when });
    } else if (value === ')' || value === ']' || value === '}') {
      const open = value === ')' ? '(' : value === ']' ? '[' : '{';
      for (let at = stack.length - 1; at >= base; at--) {
        if (stack[at].open !== open) continue;
        stack.length = at;
        break;
      }
    } else if (ASSIGNMENTS.has(value)) {
      current.name = current.typed ?? (prev?.type === 'ident' ? prev.value : null);
      current.typed = null;
    } else if (value === ',') {
      current.name = null;
      current.typed = null;
    } else if (value === ';') {
      token('punct', value);
      endStatement();
      return;
    } else if (value === ':' && current.open !== '[' && prev?.type === 'ident') {
      current.typed = prev.value;
    } else if (value === '->' && current.when) {
      current.condition = false;
    }
    token('punct', value);
  }

  // a line break or ; after a complete statement: names end, and a when's next branch starts its conditions
  function endStatement() {
    if (!(endsOperand() || prev?.value === '}' || prev?.value === ';')) return;
    const current = top();
    if (current.open === 'top' || current.open === '{') Object.assign(current, { name: null, typed: null });
    if (current.when) current.condition = true;
  }

  function token(type, value) {
    if (type !== 'ident' && !(type === 'punct' && (value === '.' || value === '?.' || value === '!!'))) chain = null;
    prev = { type, value };
  }

  function endsOperand() {
    if (prev === null) return false;
    if (prev.type === 'punct') return prev.value === ')' || prev.value === ']' || prev.value === '!!';
    return prev.type !== 'keyword';
  }

  function calleeOf() {
    for (let at = stack.length - 1; at >= 0; at--) if (stack[at].open === '(') return stack[at].callee;
    return null;
  }

  // inside a when branch's conditions: the nearest enclosing { is a when's, before its branch's ->
  function inCondition() {
    for (let at = stack.length - 1; at >= 0; at--) {
      if (stack[at].open === '${') return false;
      if (stack[at].open === '{') return stack[at].when && stack[at].condition;
    }
    return false;
  }

  function roleOf(previous, current, end) {
    if (inCondition()) return 'case';
    const next = text.slice(skipTrivia(end), skipTrivia(end) + 3);
    if ((previous?.type === 'punct' && COMPARISONS.has(previous.value)) || /^(?:===|!==|==|!=)/.test(next)) return 'compare';
    if (INFIX_TO.test(next)) return 'key';
    if (current.open === '[' && current.subscript && previous?.value === '[' && next[0] === ']') return 'key';
    return null;
  }

  function string() {
    const start = pos;
    const raw = text.startsWith('"""', pos);
    const [previous, current] = [prev, top()];
    const literal = { kind: 'string', parts: [], start, end: start, callee: calleeOf(), name: current.name, role: null };
    literals.push(literal);
    const parts = literal.parts;
    pos += raw ? 3 : 1;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (raw && text.startsWith('"""', pos)) {
        let run = 3;
        while (text[pos + run] === '"') run++;
        append(parts, '"'.repeat(run - 3));
        pos += run;
        break;
      }
      if (!raw && c === '"') {
        pos++;
        break;
      }
      if (!raw && (c === '\n' || c === '\r')) break;
      if (!raw && c === '\\') {
        append(parts, escape());
      } else if (c === '$' && text[pos + 1] === '{') {
        pos += 2;
        nested(() => parts.push({ expression: interpolation(!raw) }));
      } else if (c === '$' && templateName()) {
        continue;
      } else if (c === '\r') {
        append(parts, '\n');
        pos += text[pos + 1] === '\n' ? 2 : 1;
      } else {
        append(parts, c);
        pos++;
      }
    }
    literal.end = pos;
    if (raw) trim(literal);
    literal.role = roleOf(previous, current, pos);
    if (literal.role === 'key') literal.name = null;
    token('literal', null);

    function templateName() {
      TEMPLATE_NAME.lastIndex = pos + 1;
      const name = TEMPLATE_NAME.exec(text)?.[0];
      if (name === undefined) return false;
      parts.push({ expression: name });
      pos += 1 + name.length;
      return true;
    }
  }

  // applies a .trimIndent() or .trimMargin() right after a raw string to its parts
  function trim(literal) {
    TRIM.lastIndex = literal.end;
    const call = TRIM.exec(text);
    if (call === null) return;
    const lines = linesOf(literal.parts);
    const last = lines.length - 1;
    const blank = (line) => line.every((part) => typeof part === 'string' && part.trim() === '');
    const kept = lines.filter((line, index) => !((index === 0 || index === last) && blank(line)));
    let trimmed;
    if (call[1] === 'trimIndent') {
      const indents = lines.filter((line) => !blank(line)).map((line) => (typeof line[0] === 'string' ? line[0].length - line[0].trimStart().length : 0));
      const indent = indents.length === 0 ? 0 : Math.min(...indents);
      trimmed = kept.map((line) => (typeof line[0] === 'string' ? [line[0].slice(indent), ...line.slice(1)] : line));
    } else {
      const prefix = call[2] === undefined ? '|' : call[2].replace(/\\(.)/g, '$1');
      trimmed = kept.map((line) => {
        const first = line[0];
        const at = typeof first === 'string' ? first.search(/\S/) : -1;
        return at >= 0 && first.startsWith(prefix, at) ? [first.slice(at + prefix.length), ...line.slice(1)] : line;
      });
    }
    literal.parts = [];
    trimmed.forEach((line, index) => {
      if (index > 0) append(literal.parts, '\n');
      for (const part of line) {
        if (typeof part === 'string') append(literal.parts, part);
        else literal.parts.push(part);
      }
    });
  }

  function escape() {
    const c = text[pos + 1];
    if (c === undefined || c === '\n' || c === '\r') {
      pos++;
      return '\\';
    }
    if (c in SIMPLE_ESCAPES) {
      pos += 2;
      return SIMPLE_ESCAPES[c];
    }
    if (c === 'u' && /^[\da-fA-F]{4}$/.test(text.slice(pos + 2, pos + 6))) {
      pos += 6;
      return String.fromCharCode(parseInt(text.slice(pos - 4, pos), 16));
    }
    pos += 2;
    return `\\${c}`;
  }

  // lexes an interpolation from after its ${, past its }; returns its source
  function interpolation(singleLine) {
    const saved = { prev, chain };
    stack.push(level('${'));
    prev = { type: 'punct', value: '{' };
    chain = null;
    const state = { singleLine, end: pos };
    const from = pos;
    code(state);
    stack.length--;
    ({ prev, chain } = saved);
    return text.slice(from, state.end).trim();
  }

  function character() {
    pos++;
    if (text[pos] === '\\') pos += 2;
    while (pos < text.length && text[pos] !== "'" && text[pos] !== '\n' && text[pos] !== '\r') pos++;
    if (text[pos] === "'") pos++;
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

// a string's parts split into lines at their line breaks
function linesOf(parts) {
  const lines = [[]];
  for (const part of parts) {
    if (typeof part !== 'string') {
      lines.at(-1).push(part);
      continue;
    }
    part.split('\n').forEach((piece, index) => {
      if (index > 0) lines.push([]);
      if (piece !== '') lines.at(-1).push(piece);
    });
  }
  return lines;
}

function append(parts, value) {
  if (value === '') return;
  if (typeof parts.at(-1) === 'string') parts[parts.length - 1] += value;
  else parts.push(value);
}

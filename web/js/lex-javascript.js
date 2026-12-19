/** @typedef {{ kind: 'string'|'template'|'tagged'|'jsxText'|'jsxAttribute'|'bytes'|'doc', parts: (string | { expression: string })[],
               start: number, end: number, callee: string|null, name: string|null, role: 'module'|'key'|'compare'|'case'|null }} Literal */

const MAX_DEPTH = 1000;
const KEYWORDS = new Set([
  'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', 'default', 'delete', 'do', 'else', 'export', 'extends',
  'finally', 'for', 'function', 'if', 'import', 'in', 'instanceof', 'let', 'new', 'return', 'switch', 'throw', 'try', 'typeof', 'var',
  'void', 'while', 'with', 'yield',
]);
// keywords inside an expression, which keep the name its literals are the value of
const EXPRESSION_KEYWORDS = new Set(['await', 'delete', 'in', 'instanceof', 'new', 'typeof', 'void', 'yield']);
const ASSIGNMENTS = new Set(['=', '+=', '-=', '*=', '/=', '%=', '**=', '<<=', '>>=', '>>>=', '&=', '|=', '^=', '&&=', '||=', '??=']);
const COMPARISONS = new Set(['==', '===', '!=', '!==']);
const INLINE = new Set(['a', 'abbr', 'b', 'br', 'code', 'em', 'i', 'mark', 's', 'small', 'span', 'strong', 'sub', 'sup', 'time', 'u']);
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };
const SIMPLE_ESCAPES = { n: '\n', r: '\r', t: '\t', b: '\b', f: '\f', v: '\v', 0: '\0' };
const IDENTIFIER = /#?[\p{ID_Start}$_][\p{ID_Continue}$\u200c\u200d]*/uy;
const NUMBER = /(?:0[xXoObB][\da-fA-F_]+|(?:\d[\d_]*\.?[\d_]*|\.\d[\d_]*)(?:[eE][+-]?\d+)?)n?/y;
const PUNCTUATOR = /(?:>>>=|\.\.\.|===|!==|\*\*=|<<=|>>=|>>>|&&=|\|\|=|\?\?=|=>|==|!=|<=|>=|&&|\|\||\?\?|\?\.(?!\d)|\+\+|--|\+=|-=|\*=|\/=|%=|&=|\|=|\^=|\*\*|<<|>>|[^])/y;
const FLAGS = /[\p{ID_Continue}$]*/uy;
const JSX_NAME = /[\p{ID_Start}$_][\p{ID_Continue}$\-:.]*/uy;
const JSX_ATTRIBUTE = /[^\s=/>{}"'<]+/y;
const GENERIC = /\s*[\p{ID_Start}$_][\p{ID_Continue}$]*\s*(?:,|extends\b)/uy;
const ELEMENT_START = /[\p{L}_$>]/u;
const COMMENTS = /\/\*[^]*?(?:\*\/|$)|\/\/.*/g;

/** A JavaScript or TypeScript file's literals in source order; JSX read when `jsx`, TypeScript's generics told from JSX when also `typescript`. */
export function javascriptLiterals(text, { jsx = false, typescript = false } = {}) {
  /** @type {Literal[]} */
  const literals = [];
  const stack = [level('top')];
  let pos = text.startsWith('#!') ? lineEnd(0) : 0;
  let depth = 0;
  let stopped = false;
  let prev = null;
  let chain = null;

  code(false);
  return literals.sort((a, b) => a.start - b.start);

  function level(open, fields = {}) {
    return { open, callee: null, name: null, typed: null, key: null, subscript: false, ...fields };
  }

  function top() {
    return stack[stack.length - 1];
  }

  // lexes code until the text's end, or past the } closing an interpolation; true when it found that }
  function code(untilBrace) {
    const base = stack.length;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (isSpace(c)) {
        pos++;
      } else if (c === '/' && text[pos + 1] === '/') {
        pos = lineEnd(pos);
      } else if (c === '/' && text[pos + 1] === '*') {
        const close = text.indexOf('*/', pos + 2);
        pos = close < 0 ? text.length : close + 2;
      } else if (c === '"' || c === "'") {
        string(c);
      } else if (c === '`') {
        template();
      } else if (c === '/' && !endsOperand()) {
        regex();
      } else if (c === '<' && jsx && !endsOperand() && startsElement()) {
        nested(() => element(null));
        token('jsx', null);
      } else if (identifier()) {
        continue;
      } else if (c >= '0' && c <= '9' || (c === '.' && text[pos + 1] >= '0' && text[pos + 1] <= '9')) {
        NUMBER.lastIndex = pos;
        pos += NUMBER.exec(text)?.[0].length || 1;
        token('number', null);
      } else if (c === '}' && untilBrace && !hasOpen('{', base)) {
        stack.length = base;
        pos++;
        return true;
      } else {
        punctuator(base);
      }
    }
    if (untilBrace) stack.length = base;
    return false;
  }

  function identifier() {
    IDENTIFIER.lastIndex = pos;
    const word = IDENTIFIER.exec(text)?.[0];
    if (word === undefined) return false;
    pos += word.length;
    if (KEYWORDS.has(word)) {
      if (!EXPRESSION_KEYWORDS.has(word)) Object.assign(top(), { name: null, typed: null });
      token('keyword', word);
      chain = word === 'import' ? [word] : null;
    } else {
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
      const calls = chain !== null && (prev?.type === 'ident' || prev?.value === 'import' || prev?.value === '?.');
      const callee = value === '(' && calls ? chain.join('.') : null;
      stack.push(level(value, { callee, subscript: value === '[' && endsOperand() }));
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
    } else if (value === ',' || value === ';') {
      current.name = null;
      current.typed = null;
    } else if (value === ':') {
      if (current.open === '{' && current.key !== null) current.name = current.key;
      else if (prev?.type === 'ident') current.typed = prev.value;
      current.key = null;
    }
    token('punct', value);
  }

  function token(type, value) {
    const current = top();
    const entryStart = current.open === '{' && prev?.type === 'punct' && (prev.value === '{' || prev.value === ',');
    if (type === 'ident' || type === 'string') current.key = entryStart ? value : null;
    else if (!(type === 'punct' && (value === '?' || value === ':'))) current.key = null;
    if (type !== 'ident' && !(type === 'punct' && (value === '.' || value === '?.'))) chain = null;
    prev = { type: type === 'string' ? 'literal' : type, value };
  }

  function endsOperand() {
    if (prev === null) return false;
    if (prev.type === 'punct') return prev.value === ')' || prev.value === ']';
    return prev.type !== 'keyword';
  }

  function hasOpen(open, base) {
    for (let at = stack.length - 1; at >= base; at--) if (stack[at].open === open) return true;
    return false;
  }

  function calleeOf() {
    for (let at = stack.length - 1; at >= 0; at--) if (stack[at].open === '(') return stack[at].callee;
    return null;
  }

  function roleOf(before, current, end) {
    if ((before?.type === 'keyword' && before.value === 'import') || (before?.type === 'ident' && before.value === 'from')) return 'module';
    if (before?.value === '(' && current.open === '(' && (current.callee === 'require' || current.callee === 'import')) return 'module';
    if (before?.type === 'keyword' && before.value === 'case') return 'case';
    const next = text.slice(skipTrivia(end), skipTrivia(end) + 3);
    if ((before?.type === 'punct' && COMPARISONS.has(before.value)) || /^(?:==|!=)/.test(next)) return 'compare';
    const entryStart = before?.type === 'punct' && (before.value === '{' || before.value === ',');
    if (current.open === '{' && entryStart && /^\??:/.test(next)) return 'key';
    if (current.open === '[' && current.subscript && before?.value === '[' && next[0] === ']') return 'key';
    return null;
  }

  function add(kind, parts, start, end, fields = {}) {
    const literal = { kind, parts, start, end, callee: calleeOf(), name: null, role: null, ...fields };
    literals.push(literal);
    return literal;
  }

  function string(quote) {
    const start = pos;
    let value = '';
    pos++;
    while (pos < text.length) {
      const c = text[pos];
      if (c === quote) {
        pos++;
        break;
      }
      if (c === '\n' || c === '\r') break;
      if (c === '\\') value += escape();
      else {
        value += c;
        pos++;
      }
    }
    const role = roleOf(prev, top(), pos);
    add('string', [value], start, pos, { role, name: role === 'key' ? null : top().name });
    token('string', value);
  }

  function template() {
    const kind = prev?.type === 'ident' || prev?.value === ')' || prev?.value === ']' ? 'tagged' : 'template';
    const [before, current, start] = [prev, top(), pos];
    const literal = add(kind, [], start, start, { name: current.name });
    let value = '';
    pos++;
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (c === '`') {
        pos++;
        break;
      }
      if (c === '\\') {
        value += escape();
      } else if (c === '$' && text[pos + 1] === '{') {
        if (value !== '') literal.parts.push(value);
        value = '';
        pos += 2;
        const from = pos;
        const closed = interpolation(null);
        literal.parts.push({ expression: text.slice(from, closed ? pos - 1 : pos).trim() });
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
    literal.role = roleOf(before, current, pos);
    token('literal', null);
  }

  // lexes the code of a ${…} or a JSX {…} from after its brace, its literals the value of `name`; true when its } closed it
  function interpolation(name) {
    stack.push(level('{', { name }));
    const base = stack.length;
    prev = { type: 'punct', value: '{' };
    chain = null;
    let closed = false;
    nested(() => {
      closed = code(true);
    });
    stack.length = base - 1;
    return closed;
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
    pos += 2;
    if (c === undefined) return '';
    if (c in SIMPLE_ESCAPES) return SIMPLE_ESCAPES[c];
    if (c === 'x' && /^[\da-fA-F]{2}$/.test(text.slice(pos, pos + 2))) {
      pos += 2;
      return String.fromCharCode(parseInt(text.slice(pos - 2, pos), 16));
    }
    if (c === 'u') {
      const braced = /^\{([\da-fA-F]+)\}/.exec(text.slice(pos, pos + 10));
      if (braced && parseInt(braced[1], 16) <= 0x10ffff) {
        pos += braced[0].length;
        return String.fromCodePoint(parseInt(braced[1], 16));
      }
      if (/^[\da-fA-F]{4}$/.test(text.slice(pos, pos + 4))) {
        pos += 4;
        return String.fromCharCode(parseInt(text.slice(pos - 4, pos), 16));
      }
    }
    if (c === '\r' && text[pos] === '\n') pos++;
    if (c === '\r' || c === '\n' || c === '\u2028' || c === '\u2029') return '';
    return c;
  }

  function regex() {
    let inClass = false;
    pos++;
    while (pos < text.length) {
      const c = text[pos];
      if (c === '\n' || c === '\r') break;
      if (c === '\\') {
        pos += text[pos + 1] === '\n' || text[pos + 1] === '\r' ? 1 : 2;
        continue;
      }
      pos++;
      if (c === '[') inClass = true;
      else if (c === ']') inClass = false;
      else if (c === '/' && !inClass) {
        FLAGS.lastIndex = pos;
        pos += FLAGS.exec(text)[0].length;
        break;
      }
    }
    token('literal', null);
  }

  function startsElement() {
    if (!ELEMENT_START.test(text[pos + 1] ?? '')) return false;
    if (!typescript) return true;
    GENERIC.lastIndex = pos + 1;
    return !GENERIC.test(text);
  }

  // lexes an element from its <, adding its text to `group` when it's an inline element inside one
  function element(group) {
    const start = stack.length;
    pos++;
    JSX_NAME.lastIndex = pos;
    const tag = JSX_NAME.exec(text)?.[0] ?? '';
    pos += tag.length;
    stack.push(level('jsx'));
    const closed = attributes();
    if (tag === 'br' && group !== null) append(group, '\n', -1, -1);
    if (!closed && !stopped) children(group !== null && INLINE.has(tag) ? group : null);
    stack.length = start;
  }

  // lexes an element's attributes up to its > or />; true for />
  function attributes() {
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (isSpace(c)) {
        pos++;
      } else if (c === '/' && text[pos + 1] === '>') {
        pos += 2;
        return true;
      } else if (c === '>') {
        pos++;
        return false;
      } else if (c === '{') {
        pos++;
        interpolation(null);
      } else {
        JSX_ATTRIBUTE.lastIndex = pos;
        const name = JSX_ATTRIBUTE.exec(text)?.[0];
        if (name === undefined) {
          pos++;
          continue;
        }
        pos += name.length;
        while (isSpace(text[pos] ?? '')) pos++;
        if (text[pos] === '=') {
          pos++;
          while (isSpace(text[pos] ?? '')) pos++;
          attributeValue(name);
        }
      }
    }
    return false;
  }

  function attributeValue(name) {
    const c = text[pos];
    if (c === '"' || c === "'") {
      const close = text.indexOf(c, pos + 1);
      const end = close < 0 ? text.length : close + 1;
      add('jsxAttribute', [decodeEntities(text.slice(pos + 1, close < 0 ? end : close))], pos, end, { name });
      pos = end;
    } else if (c === '{') {
      pos++;
      interpolation(name);
    } else if (c === '<') {
      nested(() => element(null));
    }
  }

  // lexes an element's children up to its closing tag, its text joining `shared` when the element is inline
  function children(shared) {
    let group = shared ?? newGroup();
    while (pos < text.length && !stopped) {
      const c = text[pos];
      if (c === '<' && text[pos + 1] === '/') {
        const close = text.indexOf('>', pos);
        pos = close < 0 ? text.length : close + 1;
        break;
      }
      if (c === '<') {
        JSX_NAME.lastIndex = pos + 1;
        const tag = JSX_NAME.exec(text)?.[0] ?? '';
        if (INLINE.has(tag)) {
          nested(() => element(group));
        } else {
          flush(group);
          nested(() => element(null));
        }
      } else if (c === '{') {
        child(group);
      } else {
        let end = pos;
        while (end < text.length && text[end] !== '<' && text[end] !== '{') end++;
        const raw = text.slice(pos, end);
        const first = raw.search(/\S/);
        const last = first < 0 ? -1 : pos + raw.trimEnd().length;
        append(group, cleanJsxText(decodeEntities(raw)), first < 0 ? -1 : pos + first, last);
        pos = end;
      }
    }
    if (shared === null) flush(group);
  }

  // an expression child: a lone string literal joins the text, a comment adds nothing, and other code is an expression part
  function child(group) {
    const [start, count] = [pos, literals.length];
    pos++;
    const closed = interpolation(null);
    const source = text.slice(start + 1, closed ? pos - 1 : pos).trim();
    const added = literals.slice(count);
    if (added.length === 1 && added[0].kind === 'string' && text.slice(added[0].start, added[0].end) === source) {
      literals.splice(count, 1);
      const value = added[0].parts[0];
      append(group, value, /\S/.test(value) ? start : -1, /\S/.test(value) ? pos : -1);
    } else if (source.replace(COMMENTS, '').trim() !== '') {
      group.parts.push({ expression: source });
      extend(group, start, pos);
    }
  }

  function newGroup() {
    return { parts: [], start: -1, end: -1 };
  }

  function append(group, value, start, end) {
    if (value === '') return;
    const last = group.parts.length - 1;
    if (typeof group.parts[last] === 'string') group.parts[last] += value;
    else group.parts.push(value);
    if (start >= 0) extend(group, start, end);
  }

  function extend(group, start, end) {
    if (group.start < 0 || start < group.start) group.start = start;
    if (end > group.end) group.end = end;
  }

  function flush(group) {
    const parts = group.parts;
    if (typeof parts[0] === 'string') parts[0] = parts[0].trimStart();
    if (typeof parts.at(-1) === 'string') parts[parts.length - 1] = parts.at(-1).trimEnd();
    const kept = parts.filter((part) => part !== '');
    if (kept.length > 0 && group.start >= 0) add('jsxText', kept, group.start, group.end);
    Object.assign(group, newGroup());
  }

  function skipTrivia(from) {
    let at = from;
    while (at < text.length) {
      if (isSpace(text[at])) at++;
      else if (text.startsWith('//', at)) at = lineEnd(at);
      else if (text.startsWith('/*', at)) {
        const close = text.indexOf('*/', at + 2);
        at = close < 0 ? text.length : close + 2;
      } else break;
    }
    return at;
  }

  function lineEnd(from) {
    const end = text.slice(from).search(/[\n\r]/);
    return end < 0 ? text.length : from + end;
  }
}

function isSpace(c) {
  return c === ' ' || c === '\n' || c === '\t' || c === '\r' || (c !== '' && c > '~' && /\s/.test(c)) || c === '\v' || c === '\f';
}

// JSX's whitespace rule: lines trimmed where they meet a line break, blank lines dropped, the rest joined by a space
function cleanJsxText(raw) {
  const lines = raw.split(/\r\n|\n|\r/);
  let lastFilled = -1;
  lines.forEach((line, index) => {
    if (/[^ \t]/.test(line)) lastFilled = index;
  });
  let result = '';
  lines.forEach((line, index) => {
    let trimmed = line.replace(/\t/g, ' ');
    if (index > 0) trimmed = trimmed.replace(/^ +/, '');
    if (index < lines.length - 1) trimmed = trimmed.replace(/ +$/, '');
    if (trimmed === '') return;
    result += index === lastFilled ? trimmed : `${trimmed} `;
  });
  return result;
}

function decodeEntities(text) {
  return text.replace(/&(?:#(\d+)|#[xX]([\da-fA-F]+)|([A-Za-z]+));/g, (entity, decimal, hex, name) => {
    if (name !== undefined) return ENTITIES[name] ?? entity;
    const point = decimal !== undefined ? parseInt(decimal, 10) : parseInt(hex, 16);
    return point <= 0x10ffff ? String.fromCodePoint(point) : entity;
  });
}

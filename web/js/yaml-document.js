/** Reads the YAML subset settings files use into the tree json-document.js builds, refusing the rest with its line. */

import { MAX_DEPTH, SettingsError } from './json-document.js';

/** @typedef {import('./json-document.js').SettingsNode} SettingsNode */

// the nodes aliases and merges may copy into a document, so nested aliases can't expand without bound
const MAX_NODES = 1_000_000;
const NULL = /^(?:~|null|Null|NULL|)$/;
const BOOLEAN = /^(?:true|false)$/i;
const DECIMAL = /^[-+]?\d+$/;
const OCTAL = /^0o[0-7]+$/;
const HEX = /^0x[0-9A-Fa-f]+$/;
const FLOAT = /^[-+]?(?:\.\d+|\d+(?:\.\d*)?)(?:[eE][-+]?\d+)?$/;
const INFINITY = /^([-+]?)\.(?:inf|Inf|INF)$/;
const NAN = /^\.(?:nan|NaN|NAN)$/;
const PROPERTY = /[^\s,[\]{}]+/y;
const BLOCK_HEADER = /^([|>])([-+]?)([1-9]?)([-+]?)(?:\s*|\s+#.*)$/;
const FLOW_PLAIN_END = /[,[\]{}]/;
const ESCAPES = {
  0: '\0', a: '\x07', b: '\b', t: '\t', '\t': '\t', n: '\n', v: '\v', f: '\f', r: '\r', e: '\x1b', ' ': ' ', '"': '"', '/': '/', '\\': '\\',
  N: '\x85', _: '\xa0', L: '\u2028', P: '\u2029',
};
const HEX_ESCAPES = { x: 2, u: 4, U: 8 };

const REFUSALS = {
  secondDocument: 'a second document',
  complexKey: 'a complex key',
  tabIndentation: 'a tab used for indentation',
  multilinePlain: 'a plain scalar over several lines',
  multilineQuoted: 'a quoted scalar over several lines',
  directive: 'a directive',
  unknownAlias: 'an alias to an unknown anchor',
  badIndentation: 'bad indentation',
  unclosedFlow: 'an unclosed flow collection',
  badEscape: 'a valid escape',
  tooDeep: `nesting deeper than ${MAX_DEPTH} levels`,
  aliasExpansion: 'aliases expanding to over 1,000,000 nodes',
};

/** Parses the YAML subset into a tree; throws a SettingsError naming the line and the unsupported construct or the error. */
export function parseYamlDocument(text) {
  const rows = (text.charCodeAt(0) === 0xfeff ? text.slice(1) : text).split('\n').map((row) => (row.endsWith('\r') ? row.slice(0, -1) : row));
  const { start, column, end } = documentRange(rows);
  const reader = { rows, end, anchors: new Map(), nodes: 0 };
  const first = column === null ? nextContent(reader, start) : start;
  if (first >= end) return { type: 'null', lines: [1, 1] };
  const { node, next } = valueAt(reader, first, column ?? indentOf(rows[first]), -1, true, 0);
  const after = nextContent(reader, next);
  if (after < end) throw refusal('badIndentation', after);
  return node;
}

function refusal(reason, row) {
  return new SettingsError(reason, REFUSALS[reason], row + 1);
}

// the one document's rows: from after its `---`, or from that line's own content, to its `...` or the text's end
function documentRange(rows) {
  let [start, column, end, marked, content] = [0, null, rows.length, false, false];
  for (let row = 0; row < rows.length; row++) {
    const text = rows[row];
    if (isBlank(text)) continue;
    if (text.startsWith('%') && !marked && !content) throw refusal('directive', row);
    if (isMarker(text, '---')) {
      if (marked || content) throw refusal('secondDocument', row);
      marked = true;
      start = row + 1;
      const rest = text.slice(3).search(/\S/);
      if (rest !== -1 && text[3 + rest] !== '#') [start, column, content] = [row, 3 + rest, true];
    } else if (isMarker(text, '...')) {
      end = row;
      for (let after = row + 1; after < rows.length; after++) {
        if (!isBlank(rows[after]) && !isMarker(rows[after], '...')) throw refusal('secondDocument', after);
      }
      break;
    } else {
      content = true;
    }
  }
  return { start, column, end };
}

function isMarker(text, marker) {
  return text.startsWith(marker) && (text.length === 3 || text[3] === ' ' || text[3] === '\t');
}

// a row with only whitespace, or a comment after it
function isBlank(text) {
  const at = text.search(/\S/);
  return at === -1 || text[at] === '#';
}

function indentOf(text) {
  let at = 0;
  while (text.charCodeAt(at) === 32) at++;
  return at;
}

// the first row from `row` holding more than whitespace and comments, refusing a tab in its indentation; `end` when none
function nextContent(reader, row) {
  for (; row < reader.end; row++) {
    const text = reader.rows[row];
    if (isBlank(text)) continue;
    if (/^ *\t/.test(text)) throw refusal('tabIndentation', row);
    return row;
  }
  return reader.end;
}

function isItem(text, at) {
  return text[at] === '-' && (at + 1 === text.length || text[at + 1] === ' ' || text[at + 1] === '\t');
}

function skipSpaces(text, at) {
  while (text[at] === ' ' || text[at] === '\t') at++;
  return at;
}

function restIsBlank(text, at) {
  at = skipSpaces(text, at);
  return at === text.length || text[at] === '#';
}

// a node starting at a row's column: on a key's line (`block` false), or where a block collection may start
function valueAt(reader, row, column, parent, block, depth) {
  const text = reader.rows[row];
  let at = skipSpaces(text, column);
  let anchor = null;
  while (text[at] === '&' || text[at] === '!') {
    PROPERTY.lastIndex = at;
    const property = PROPERTY.exec(text)[0];
    if (property[0] === '&') anchor = property.slice(1);
    at = skipSpaces(text, at + property.length);
  }
  const done = (node, next) => {
    if (anchor !== null) reader.anchors.set(anchor, node);
    return { node, next };
  };

  if (at === text.length || text[at] === '#') return done(...below(reader, row, parent, block, depth));
  const character = text[at];
  if (character === '*') {
    PROPERTY.lastIndex = at;
    const name = PROPERTY.exec(text)[0].slice(1);
    if (!reader.anchors.has(name)) throw refusal('unknownAlias', row);
    const node = copied(reader, reader.anchors.get(name), [row + 1, row + 1], row);
    return done(node, inlineEnd(reader, row, at + 1 + name.length, parent, 'badIndentation'));
  }
  if (character === '|' || character === '>') return done(...blockScalar(reader, row, at, parent));
  if (character === '[' || character === '{') {
    const flow = { reader, row, at, plain: false };
    const node = flowCollection(flow, depth + 1);
    if (isColon(reader.rows[flow.row], skipSpaces(reader.rows[flow.row], flow.at))) throw refusal('complexKey', row);
    return done(node, inlineEnd(reader, flow.row, flow.at, parent, 'badIndentation'));
  }
  if (character === '?' && (at + 1 === text.length || text[at + 1] === ' ')) throw refusal('complexKey', row);
  if (isItem(text, at)) {
    if (!block) throw refusal('badIndentation', row);
    return done(...sequence(reader, row, at, depth + 1));
  }
  if (keyAt(text, at) !== null) {
    if (!block) throw refusal('badIndentation', row);
    return done(...mapping(reader, row, at, depth + 1));
  }
  if (character === '"' || character === "'") {
    const quoted = quotedAt(text, at, row);
    return done({ type: 'string', value: quoted.value, lines: [row + 1, row + 1] }, inlineEnd(reader, row, quoted.end, parent, 'badIndentation'));
  }
  const end = plainEnd(text, at);
  const node = plainScalar(text.slice(at, end), [row + 1, row + 1]);
  return done(node, inlineEnd(reader, row, end, parent, 'multilinePlain'));
}

// the row after an inline value, refusing text after it on its row, or a more indented row after it
function inlineEnd(reader, row, at, parent, reason) {
  if (!restIsBlank(reader.rows[row], at)) throw refusal('badIndentation', row);
  const next = nextContent(reader, row + 1);
  if (next < reader.end && indentOf(reader.rows[next]) > parent) throw refusal(reason, next);
  return row + 1;
}

// a value on the rows after its key or dash: a more indented node, a sequence at its key's indentation, else null
function below(reader, row, parent, block, depth) {
  const next = nextContent(reader, row + 1);
  if (next < reader.end) {
    const text = reader.rows[next];
    const indent = indentOf(text);
    if (indent > parent) {
      const value = valueAt(reader, next, indent, parent, true, depth);
      return [value.node, value.next];
    }
    if (indent === parent && !block && isItem(text, indent)) return sequence(reader, next, indent, depth + 1);
  }
  return [{ type: 'null', lines: [row + 1, row + 1] }, row + 1];
}

function mapping(reader, row, indent, depth) {
  if (depth > MAX_DEPTH) throw refusal('tooDeep', row);
  const { rows } = reader;
  const slots = [];
  const explicit = new Map();
  const first = row;
  let last = row + 1;
  for (;;) {
    const text = rows[row];
    const key = keyAt(text, indent);
    if (key === null) throw refusal('badIndentation', row);
    if (key.complex) throw refusal('complexKey', row);
    const { node, next } = valueAt(reader, row, key.end, indent, false, depth);
    const keyLines = [row + 1, row + 1];
    if (key.merge && (node.type === 'object' || (node.type === 'array' && node.items.every((item) => item.type === 'object')))) {
      slots.push({ merge: node.type === 'object' ? [node] : node.items, lines: keyLines });
    } else {
      // a duplicate key keeps its first position and its last value, as JSON.parse does
      const entry = { key: key.text, keyLines, value: node };
      if (explicit.has(key.text)) slots[explicit.get(key.text)].entry = entry;
      else {
        explicit.set(key.text, slots.length);
        slots.push({ entry });
      }
    }
    last = Math.max(last, node.lines[1]);
    const after = nextContent(reader, next);
    if (after >= reader.end) return [mapped(reader, slots, explicit, [first + 1, last], row), after];
    const afterIndent = indentOf(rows[after]);
    if (afterIndent < indent) return [mapped(reader, slots, explicit, [first + 1, last], row), after];
    if (afterIndent > indent) throw refusal('badIndentation', after);
    row = after;
  }
}

// a mapping's entries in order, each merge adding the merged mappings' keys the mapping doesn't set, at the merge's place
function mapped(reader, slots, explicit, lines, row) {
  const entries = [];
  const seen = new Set(explicit.keys());
  for (const slot of slots) {
    if (slot.entry !== undefined) {
      entries.push(slot.entry);
      continue;
    }
    for (const source of slot.merge) {
      for (const entry of source.entries) {
        if (seen.has(entry.key)) continue;
        seen.add(entry.key);
        entries.push({ key: entry.key, keyLines: slot.lines, value: copied(reader, entry.value, slot.lines, row) });
      }
    }
  }
  return { type: 'object', entries, lines };
}

function sequence(reader, row, indent, depth) {
  if (depth > MAX_DEPTH) throw refusal('tooDeep', row);
  const { rows } = reader;
  const items = [];
  const first = row;
  let last = row + 1;
  for (;;) {
    const { node, next } = valueAt(reader, row, indent + 1, indent, true, depth);
    items.push(node);
    last = Math.max(last, node.lines[1]);
    const after = nextContent(reader, next);
    const lines = [first + 1, last];
    if (after >= reader.end) return [{ type: 'array', items, lines }, after];
    const afterIndent = indentOf(rows[after]);
    if (afterIndent > indent) throw refusal('badIndentation', after);
    if (afterIndent < indent || !isItem(rows[after], indent)) return [{ type: 'array', items, lines }, after];
    row = after;
  }
}

// a block mapping key at a column: its text, where its value starts, and whether it's a merge or a complex key; null when the row isn't one
function keyAt(text, at) {
  const character = text[at];
  if (character === '?' && (at + 1 === text.length || text[at + 1] === ' ')) return { complex: true };
  if (character === '"' || character === "'") {
    let quoted;
    try {
      quoted = quotedAt(text, at, 0);
    } catch {
      return null;
    }
    const colon = skipSpaces(text, quoted.end);
    return isColon(text, colon) ? { text: quoted.value, end: colon + 1, merge: false } : null;
  }
  if ('[]{}#&*!|>%@`'.includes(character) || isItem(text, at)) return null;
  for (let index = at; index < text.length; index++) {
    const code = text[index];
    if (code === '#' && (text[index - 1] === ' ' || text[index - 1] === '\t')) return null;
    if (code === ':' && isColon(text, index)) {
      const key = text.slice(at, index).trimEnd();
      return { text: key, end: index + 1, merge: key === '<<' };
    }
  }
  return null;
}

function isColon(text, at) {
  return text[at] === ':' && (at + 1 === text.length || text[at + 1] === ' ' || text[at + 1] === '\t');
}

// where a block plain scalar ends: at a comment or the row's end, before trailing whitespace
function plainEnd(text, at) {
  let end = text.length;
  for (let index = at + 1; index < text.length; index++) {
    if (text[index] === '#' && (text[index - 1] === ' ' || text[index - 1] === '\t')) {
      end = index;
      break;
    }
  }
  while (end > at && (text[end - 1] === ' ' || text[end - 1] === '\t')) end--;
  return end;
}

function plainScalar(text, lines) {
  if (NULL.test(text)) return { type: 'null', lines };
  if (BOOLEAN.test(text)) return { type: 'boolean', value: text.toLowerCase() === 'true', lines };
  let value = null;
  if (DECIMAL.test(text) || FLOAT.test(text) || HEX.test(text)) value = Number(text);
  else if (OCTAL.test(text)) value = parseInt(text.slice(2), 8);
  else if (NAN.test(text)) value = NaN;
  else if (INFINITY.test(text)) value = INFINITY.exec(text)[1] === '-' ? -Infinity : Infinity;
  return value === null ? { type: 'string', value: text, lines } : { type: 'number', value, text, lines };
}

// a quoted scalar on one row: its value and the column after its closing quote
function quotedAt(text, at, row) {
  const quote = text[at];
  let value = '';
  for (let index = at + 1; index < text.length; index++) {
    const character = text[index];
    if (quote === "'" && character === "'") {
      if (text[index + 1] !== "'") return { value, end: index + 1 };
      value += "'";
      index++;
    } else if (quote === '"' && character === '"') {
      return { value, end: index + 1 };
    } else if (quote === '"' && character === '\\') {
      const escape = text[index + 1];
      if (Object.hasOwn(ESCAPES, escape)) {
        value += ESCAPES[escape];
        index++;
      } else if (Object.hasOwn(HEX_ESCAPES, escape)) {
        const digits = text.slice(index + 2, index + 2 + HEX_ESCAPES[escape]);
        if (!/^[0-9A-Fa-f]+$/.test(digits) || digits.length < HEX_ESCAPES[escape]) throw refusal('badEscape', row);
        const code = parseInt(digits, 16);
        if (code > 0x10ffff) throw refusal('badEscape', row);
        value += String.fromCodePoint(code);
        index += 1 + digits.length;
      } else if (index + 1 === text.length) {
        throw refusal('multilineQuoted', row);
      } else {
        throw refusal('badEscape', row);
      }
    } else {
      value += character;
    }
  }
  throw refusal('multilineQuoted', row);
}

// a literal or folded block scalar from its indicator's row to its last content row
function blockScalar(reader, row, at, parent) {
  const { rows } = reader;
  const header = BLOCK_HEADER.exec(rows[row].slice(at));
  if (header === null || (header[2] !== '' && header[4] !== '')) throw refusal('badIndentation', row);
  const [, style, chompFirst, explicit, chompLast] = header;
  const chomp = chompFirst || chompLast;
  let indent = explicit === '' ? null : Math.max(parent, 0) + Number(explicit);
  if (indent === null) {
    for (let next = row + 1; next < reader.end; next++) {
      if (rows[next].trim() === '') continue;
      indent = indentOf(rows[next]);
      break;
    }
  }
  const lines = [];
  let next = row + 1;
  let lastContent = row;
  if (indent !== null && indent > parent) {
    for (; next < reader.end; next++) {
      const text = rows[next];
      if (text.trim() === '' && indentOf(text) <= indent) {
        lines.push('');
        continue;
      }
      if (indentOf(text) < indent) break;
      lines.push(text.slice(indent));
      lastContent = next;
    }
  }
  const trailing = next - 1 - lastContent;
  const content = lines.slice(0, lines.length - trailing);
  let value = style === '|' ? content.join('\n') : folded(content);
  if (content.length > 0 && chomp !== '-') value += '\n';
  if (chomp === '+') value += '\n'.repeat(trailing);
  return [{ type: 'string', value, lines: [row + 1, lastContent + 1] }, lastContent + 1];
}

// folds a block scalar's lines: a break between two lines that don't start with whitespace becomes a space, unless empty lines stand between
function folded(lines) {
  let value = '';
  let previous = null;
  let empty = 0;
  for (const line of lines) {
    if (line === '') {
      empty++;
      continue;
    }
    const indented = line[0] === ' ' || line[0] === '\t';
    if (previous === null) value += '\n'.repeat(empty);
    else if (previous === 'text' && !indented) value += empty === 0 ? ' ' : '\n'.repeat(empty);
    else value += '\n'.repeat(empty + 1);
    value += line;
    previous = indented ? 'indented' : 'text';
    empty = 0;
  }
  return value;
}

// a node's copy at an alias or a merge, with every line moved to the alias's or merge's line
function copied(reader, node, lines, row) {
  reader.nodes++;
  if (reader.nodes > MAX_NODES) throw refusal('aliasExpansion', row);
  if (node.type === 'object') {
    const entries = node.entries.map((entry) => ({ key: entry.key, keyLines: lines, value: copied(reader, entry.value, lines, row) }));
    return { type: 'object', entries, lines };
  }
  if (node.type === 'array') return { type: 'array', items: node.items.map((item) => copied(reader, item, lines, row)), lines };
  return { ...node, lines };
}

// a flow sequence or mapping from `flow.row` and `flow.at`, which it leaves after the closing bracket
function flowCollection(flow, depth) {
  if (depth > MAX_DEPTH) throw refusal('tooDeep', flow.row);
  const { reader } = flow;
  const open = flow.row;
  const mapping = reader.rows[flow.row][flow.at] === '{';
  const close = mapping ? '}' : ']';
  const entries = [];
  const items = [];
  const positions = new Map();
  flow.at++;
  for (;;) {
    flowSpace(flow, open);
    const text = reader.rows[flow.row];
    if (text[flow.at] === close) break;
    if (mapping) {
      const character = text[flow.at];
      if (character === '[' || character === '{' || (character === '?' && /[\s]/.test(text[flow.at + 1] ?? ' '))) {
        throw refusal('complexKey', flow.row);
      }
      const keyRow = flow.row;
      const key = flowScalar(flow, open);
      flowSpace(flow, open);
      let value = { type: 'null', lines: [keyRow + 1, keyRow + 1] };
      if (reader.rows[flow.row][flow.at] === ':') {
        flow.at++;
        flowSpace(flow, open);
        const next = reader.rows[flow.row][flow.at];
        if (next !== ',' && next !== '}') value = flowValue(flow, open, depth);
      }
      const entry = { key: key.text, keyLines: [keyRow + 1, keyRow + 1], value };
      if (positions.has(entry.key)) entries[positions.get(entry.key)] = entry;
      else {
        positions.set(entry.key, entries.length);
        entries.push(entry);
      }
    } else {
      items.push(flowValue(flow, open, depth));
    }
    const crossed = flowSpace(flow, open);
    const after = reader.rows[flow.row][flow.at];
    if (after === ',') flow.at++;
    else if (after !== close) {
      // a plain scalar running onto a more indented row continues over lines; text at the collection's indentation means it's unclosed
      const continued = crossed && flow.plain && indentOf(reader.rows[flow.row]) > indentOf(reader.rows[open]);
      throw continued ? refusal('multilinePlain', flow.row) : refusal('unclosedFlow', open);
    }
  }
  flow.at++;
  const lines = [open + 1, flow.row + 1];
  return mapping ? { type: 'object', entries, lines } : { type: 'array', items, lines };
}

// skips whitespace, line breaks and comments inside a flow collection; true when it passed a line break
function flowSpace(flow, open) {
  const { reader } = flow;
  let crossed = false;
  for (;;) {
    const text = reader.rows[flow.row];
    flow.at = skipSpaces(text, flow.at);
    if (flow.at < text.length && text[flow.at] !== '#') return crossed;
    if (flow.row + 1 >= reader.end) throw refusal('unclosedFlow', open);
    flow.row++;
    flow.at = 0;
    crossed = true;
  }
}

function flowValue(flow, open, depth) {
  const { reader } = flow;
  let text = reader.rows[flow.row];
  let anchor = null;
  while (text[flow.at] === '&' || text[flow.at] === '!') {
    PROPERTY.lastIndex = flow.at;
    const property = PROPERTY.exec(text)[0];
    if (property[0] === '&') anchor = property.slice(1);
    flow.at += property.length;
    flowSpace(flow, open);
    text = reader.rows[flow.row];
  }
  let node;
  const character = text[flow.at];
  flow.plain = false;
  if (character === '[' || character === '{') {
    node = flowCollection(flow, depth + 1);
    flow.plain = false;
  } else if (character === '*') {
    PROPERTY.lastIndex = flow.at;
    const name = PROPERTY.exec(text)[0].slice(1);
    if (!reader.anchors.has(name)) throw refusal('unknownAlias', flow.row);
    node = copied(reader, reader.anchors.get(name), [flow.row + 1, flow.row + 1], flow.row);
    flow.at += 1 + name.length;
  } else {
    node = flowScalar(flow, open).node;
  }
  if (anchor !== null) reader.anchors.set(anchor, node);
  return node;
}

// a quoted or plain scalar inside a flow collection, with its text for a key; a plain one ends at an indicator, a colon or a comment
function flowScalar(flow, open) {
  const { reader } = flow;
  const text = reader.rows[flow.row];
  const lines = [flow.row + 1, flow.row + 1];
  const character = text[flow.at];
  if (character === '"' || character === "'") {
    const quoted = quotedAt(text, flow.at, flow.row);
    flow.at = quoted.end;
    flow.plain = false;
    return { text: quoted.value, node: { type: 'string', value: quoted.value, lines } };
  }
  let end = flow.at;
  for (; end < text.length; end++) {
    const at = text[end];
    if (FLOW_PLAIN_END.test(at)) break;
    if (at === '#' && (text[end - 1] === ' ' || text[end - 1] === '\t')) break;
    if (at === ':' && (end + 1 === text.length || /[\s,[\]{}]/.test(text[end + 1]))) break;
  }
  const plain = text.slice(flow.at, end).trimEnd();
  if (plain === '') throw refusal('unclosedFlow', open);
  flow.at = end;
  flow.plain = end === text.length || text[end] === '#' || text[end] === ' ';
  return { text: plain, node: plainScalar(plain, lines) };
}

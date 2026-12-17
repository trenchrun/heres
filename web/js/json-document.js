/** Reads JSON, with comments and trailing commas, into a settings tree whose nodes carry their lines. */

/** @typedef {[number, number]} Lines   first and last line, from 1 */
/** @typedef {{ type: 'object', entries: { key: string, keyLines: Lines, value: SettingsNode }[], lines: Lines }
             | { type: 'array', items: SettingsNode[], lines: Lines }
             | { type: 'string', value: string, lines: Lines } | { type: 'number', value: number, text: string, lines: Lines }
             | { type: 'boolean', value: boolean, lines: Lines } | { type: 'null', lines: Lines }} SettingsNode */

/** The deepest nesting of objects and arrays either reader accepts. */
export const MAX_DEPTH = 1000;

const NUMBER = /-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?/y;
const TOKEN = /[\w$.+-]+/y;
const STRING_RUN = /[^"\\\n]*/y;
const ESCAPES = { '"': '"', '\\': '\\', '/': '/', b: '\b', f: '\f', n: '\n', r: '\r', t: '\t' };
const HEX4 = /^[0-9A-Fa-f]{4}$/;
const LITERALS = { true: true, false: false, null: null };

/** An error reading a settings document: `reason` names what was expected, `line` where. Shared with yaml-document.js. */
export class SettingsError extends Error {
  constructor(reason, message, line) {
    super(`${message} on line ${line}`);
    this.name = 'SettingsError';
    this.reason = reason;
    this.line = line;
  }
}

/** Parses JSON, also taking line and block comments and trailing commas, into a tree; throws a SettingsError with the reason and line. */
export function parseJsonDocument(text) {
  const reader = { text, at: text.charCodeAt(0) === 0xfeff ? 1 : 0, line: 1 };
  skip(reader);
  if (reader.at >= text.length) throw new SettingsError('emptyDocument', 'an empty document', reader.line);
  const root = value(reader, 0);
  skip(reader);
  if (reader.at < text.length) throw new SettingsError('textAfterValue', 'text after the value', reader.line);
  return root;
}

function skip(reader) {
  const { text } = reader;
  while (reader.at < text.length) {
    const code = text.charCodeAt(reader.at);
    if (code === 10) {
      reader.line++;
      reader.at++;
    } else if (code === 32 || code === 9 || code === 13) {
      reader.at++;
    } else if (code === 47 && text[reader.at + 1] === '/') {
      const end = text.indexOf('\n', reader.at);
      reader.at = end === -1 ? text.length : end;
    } else if (code === 47 && text[reader.at + 1] === '*') {
      const end = text.indexOf('*/', reader.at + 2);
      if (end === -1) throw new SettingsError('unclosedComment', 'an unclosed comment', reader.line);
      for (let at = reader.at; at < end; at++) if (text.charCodeAt(at) === 10) reader.line++;
      reader.at = end + 2;
    } else {
      return;
    }
  }
}

function value(reader, depth) {
  const { text } = reader;
  const character = text[reader.at];
  if (character === '{' || character === '[') {
    if (depth >= MAX_DEPTH) throw new SettingsError('tooDeep', `nesting deeper than ${MAX_DEPTH} levels`, reader.line);
    return character === '{' ? object(reader, depth + 1) : array(reader, depth + 1);
  }
  const line = reader.line;
  if (character === '"') return { type: 'string', value: string(reader), lines: [line, line] };
  TOKEN.lastIndex = reader.at;
  const token = TOKEN.exec(text)?.[0];
  if (token === undefined) throw new SettingsError('expectedValue', 'a value', line);
  reader.at += token.length;
  if (Object.hasOwn(LITERALS, token)) {
    const literal = LITERALS[token];
    return literal === null ? { type: 'null', lines: [line, line] } : { type: 'boolean', value: literal, lines: [line, line] };
  }
  NUMBER.lastIndex = 0;
  if (NUMBER.exec(token)?.[0] === token) return { type: 'number', value: Number(token), text: token, lines: [line, line] };
  if (/^[-+.\d]/.test(token)) throw new SettingsError('badNumber', `a number, not ${token}`, line);
  throw new SettingsError('bareWord', `a quoted string, not the bare word ${token}`, line);
}

function object(reader, depth) {
  const { text } = reader;
  const start = reader.line;
  const entries = [];
  const positions = new Map();
  reader.at++;
  for (;;) {
    skip(reader);
    if (reader.at >= text.length) throw new SettingsError('unclosedContainer', 'an unclosed object', start);
    if (text[reader.at] === '}') break;
    if (text[reader.at] !== '"') {
      TOKEN.lastIndex = reader.at;
      if (TOKEN.test(text)) throw new SettingsError('bareWord', 'a quoted key', reader.line);
      throw new SettingsError('expectedKey', 'a key', reader.line);
    }
    const keyLine = reader.line;
    const key = string(reader);
    skip(reader);
    if (reader.at >= text.length) throw new SettingsError('unclosedContainer', 'an unclosed object', start);
    if (text[reader.at] !== ':') throw new SettingsError('missingColon', 'a colon after the key', reader.line);
    reader.at++;
    skip(reader);
    if (reader.at >= text.length) throw new SettingsError('unclosedContainer', 'an unclosed object', start);
    const entry = { key, keyLines: [keyLine, keyLine], value: value(reader, depth) };
    // a duplicate key keeps its first position and its last value, as JSON.parse does
    if (positions.has(key)) entries[positions.get(key)] = entry;
    else {
      positions.set(key, entries.length);
      entries.push(entry);
    }
    if (!separator(reader, '}', start)) break;
  }
  reader.at++;
  return { type: 'object', entries, lines: [start, reader.line] };
}

function array(reader, depth) {
  const { text } = reader;
  const start = reader.line;
  const items = [];
  reader.at++;
  for (;;) {
    skip(reader);
    if (reader.at >= text.length) throw new SettingsError('unclosedContainer', 'an unclosed array', start);
    if (text[reader.at] === ']') break;
    items.push(value(reader, depth));
    if (!separator(reader, ']', start)) break;
  }
  reader.at++;
  return { type: 'array', items, lines: [start, reader.line] };
}

// after a container's value: true past a comma, false at the closing character
function separator(reader, close, start) {
  skip(reader);
  const character = reader.text[reader.at];
  if (character === ',') {
    reader.at++;
    return true;
  }
  if (character === close) return false;
  if (character === undefined) {
    throw new SettingsError('unclosedContainer', close === '}' ? 'an unclosed object' : 'an unclosed array', start);
  }
  throw new SettingsError('missingComma', 'a comma between values', reader.line);
}

function string(reader) {
  const { text } = reader;
  const line = reader.line;
  let result = '';
  reader.at++;
  for (;;) {
    STRING_RUN.lastIndex = reader.at;
    const run = STRING_RUN.exec(text)[0];
    result += run;
    reader.at += run.length;
    const character = text[reader.at];
    if (character === '"') {
      reader.at++;
      return result;
    }
    if (character !== '\\') throw new SettingsError('unclosedString', 'an unclosed string', line);
    const escape = text[reader.at + 1];
    if (escape === 'u' && HEX4.test(text.slice(reader.at + 2, reader.at + 6))) {
      // each \u escape is one UTF-16 unit, so a surrogate pair's two escapes join into one character
      result += String.fromCharCode(parseInt(text.slice(reader.at + 2, reader.at + 6), 16));
      reader.at += 6;
    } else if (Object.hasOwn(ESCAPES, escape)) {
      result += ESCAPES[escape];
      reader.at += 2;
    } else {
      throw new SettingsError('badEscape', 'a valid escape', line);
    }
  }
}

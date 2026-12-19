/** Reads Apple strings files, String Catalogs and Android string resources as table rows of key and text. */

import { parseJsonDocument, SettingsError } from './json-document.js';
import { textRuns } from './shown-text.js';
import { xmlTokens, XmlError } from './xml.js';

const BARE = /[A-Za-z0-9_$+/:.-]+/y;
const STRING_RUN = /[^"\\]*/y;
const HEX4 = /^[0-9A-Fa-f]{4}$/;
const OCTAL3 = /^[0-7]{3}$/;
const STRINGS_ESCAPES = { n: '\n', t: '\t', r: '\r' };
const ANDROID_ESCAPES = { n: '\n', t: '\t' };
const CATALOG_SKIPPED = new Set(['stringUnit', 'variations', 'substitutions']);
const XML_SPACE = /[ \t\r\n]/;

/** A translation file's format by its path: an Apple strings file, a String Catalog, or Android string resources; null for other files. */
export function translationFormat(path) {
  const parts = path.split('/');
  const name = parts.at(-1);
  if (/\.strings$/i.test(name)) return 'strings';
  if (/\.xcstrings$/i.test(name)) return 'catalog';
  const folder = parts.at(-2) ?? '';
  if (name === 'strings.xml' && (folder === 'values' || folder.startsWith('values-')) && parts.at(-3) === 'res') return 'android';
  return null;
}

/** An error reading a translation file: `reason` names what was expected, `line` where. */
export class TranslationError extends Error {
  constructor(reason, message, line) {
    super(`${message} on line ${line}`);
    this.name = 'TranslationError';
    this.reason = reason;
    this.line = line;
  }
}

/** A translation file's texts as table rows, one per text, in source order; throws TranslationError. */
export function translationLeaves(text, path) {
  const rows = formatRows(text, translationFormat(path));
  // one table holds the file's rows, so the prose view draws them as one
  const table = { type: 'table', align: (rows[0]?.cells ?? []).map(() => null) };
  for (const leaf of rows) leaf.containers = [table];
  return rows;
}

function formatRows(text, format) {
  switch (format) {
    case 'strings':
      return stringsRows(text);
    case 'catalog':
      return catalogRows(text);
    case 'android':
      return androidRows(text);
    default:
      return [];
  }
}

function row(cells, lines) {
  return { type: 'row', header: false, cells, containers: [], lines };
}

function keyCell(key) {
  return [{ text: key, code: true }];
}

// an old-style property list of `key = value;` entries, each a row from its key's first line to its semicolon
function stringsRows(text) {
  const reader = { text, at: text.charCodeAt(0) === 0xfeff ? 1 : 0, line: 1 };
  const rows = [];
  for (;;) {
    skipStrings(reader);
    if (reader.at >= text.length) return rows;
    const first = reader.line;
    const key = stringsWord(reader);
    if (key === null) throw new TranslationError('expectedKey', 'expected a key, quoted or a bare word', reader.line);
    skipStrings(reader);
    let value = key;
    if (text[reader.at] === '=') {
      reader.at++;
      skipStrings(reader);
      value = stringsWord(reader);
      if (value === null) throw new TranslationError('expectedValue', `expected a value after ${key} =`, reader.line);
      skipStrings(reader);
      if (text[reader.at] !== ';') throw new TranslationError('expectedSemicolon', `expected ; after the value of ${key}`, reader.line);
    } else if (text[reader.at] !== ';') {
      throw new TranslationError('expectedEquals', `expected = or ; after the key ${key}`, reader.line);
    }
    reader.at++;
    rows.push(row([keyCell(key), textRuns([value])], [first, reader.line]));
  }
}

function skipStrings(reader) {
  const { text } = reader;
  while (reader.at < text.length) {
    const character = text[reader.at];
    if (character === '\n') {
      reader.line++;
      reader.at++;
    } else if (/\s/.test(character)) {
      reader.at++;
    } else if (text.startsWith('//', reader.at)) {
      const end = text.indexOf('\n', reader.at);
      reader.at = end === -1 ? text.length : end;
    } else if (text.startsWith('/*', reader.at)) {
      const end = text.indexOf('*/', reader.at + 2);
      if (end === -1) throw new TranslationError('unterminatedComment', 'expected */ closing the comment', reader.line);
      advance(reader, end + 2);
    } else {
      return;
    }
  }
}

// a quoted string with its escapes decoded, or a bare word; null when neither starts here
function stringsWord(reader) {
  const { text } = reader;
  if (text[reader.at] !== '"') {
    BARE.lastIndex = reader.at;
    const word = BARE.exec(text)?.[0];
    if (word === undefined) return null;
    reader.at += word.length;
    return word;
  }
  const line = reader.line;
  let result = '';
  let at = reader.at + 1;
  for (;;) {
    STRING_RUN.lastIndex = at;
    const run = STRING_RUN.exec(text)[0];
    result += run;
    at += run.length;
    if (at >= text.length) throw new TranslationError('unterminatedString', 'expected " closing the string', line);
    if (text[at] === '"') {
      advance(reader, at + 1);
      return result;
    }
    const escape = text[at + 1];
    if (escape === 'U' && HEX4.test(text.slice(at + 2, at + 6))) {
      // each \U escape is one UTF-16 unit, so a surrogate pair's two escapes join into one character
      result += String.fromCharCode(parseInt(text.slice(at + 2, at + 6), 16));
      at += 6;
    } else if (OCTAL3.test(text.slice(at + 1, at + 4))) {
      result += String.fromCharCode(parseInt(text.slice(at + 1, at + 4), 8));
      at += 4;
    } else if (escape === undefined) {
      throw new TranslationError('unterminatedString', 'expected " closing the string', line);
    } else {
      result += STRINGS_ESCAPES[escape] ?? escape;
      at += 2;
    }
  }
}

function advance(reader, to) {
  for (let at = reader.text.indexOf('\n', reader.at); at !== -1 && at < to; at = reader.text.indexOf('\n', at + 1)) reader.line++;
  reader.at = to;
}

// Xcode's JSON: each stringUnit.value under a key's localizations is a row labelled by its language and the names down to it
function catalogRows(text) {
  let root;
  try {
    root = parseJsonDocument(text);
  } catch (error) {
    if (!(error instanceof SettingsError)) throw error;
    throw new TranslationError('invalidJson', `expected valid JSON, not ${detail(error)}`, error.line);
  }
  const strings = root.type === 'object' ? entryOf(root, 'strings') : undefined;
  if (strings?.value.type !== 'object') throw new TranslationError('noStrings', 'expected a top-level "strings" object', 1);
  const source = entryOf(root, 'sourceLanguage')?.value;
  const sourceLanguage = source?.type === 'string' ? source.value : null;
  const rows = [];
  for (const { key, keyLines, value } of strings.value.entries) {
    const units = [];
    const localizations = value.type === 'object' ? entryOf(value, 'localizations')?.value : undefined;
    if (localizations?.type === 'object') {
      for (const language of localizations.entries) collectUnits(language.value, [language.key], units);
    }
    if (sourceLanguage !== null && !units.some((unit) => unit.labels[0] === sourceLanguage)) {
      rows.push(row([keyCell(key), [{ text: sourceLanguage }], textRuns([key])], [...keyLines]));
    }
    for (const unit of units) rows.push(row([keyCell(key), [{ text: unit.labels.join(' · ') }], textRuns([unit.text])], [...unit.lines]));
  }
  return rows;
}

function collectUnits(node, labels, units) {
  if (node.type !== 'object') return;
  for (const { key, value } of node.entries) {
    if (key === 'stringUnit') {
      const unit = value.type === 'object' ? entryOf(value, 'value')?.value : undefined;
      if (unit?.type === 'string') units.push({ labels, text: unit.value, lines: unit.lines });
    } else {
      collectUnits(value, CATALOG_SKIPPED.has(key) ? labels : [...labels, key], units);
    }
  }
}

function entryOf(object, key) {
  return object.entries.find((entry) => entry.key === key);
}

// `<string>`, `<plurals>` items and `<string-array>` items under `<resources>`, each a row from its start tag's line to its end tag's
function androidRows(text) {
  const lineOf = lineCounter(text);
  const rows = [];
  // depth: the elements open before the token; group: the open plurals or string-array; entry: the open element whose text is a row's
  let depth = 0;
  let group = null;
  let entry = null;
  const close = (token) => {
    rows.push(row([keyCell(entry.key), textRuns([androidText(entry.text)])], [entry.first, lineOf(token.start)]));
    entry = null;
  };
  try {
    for (const token of xmlTokens(text)) {
      if (token.type === 'text') {
        if (entry !== null) entry.text += token.text;
      } else if (token.type === 'close') {
        depth--;
        if (entry?.depth === depth) close(token);
        if (depth === 1) group = null;
      } else {
        if (depth === 0 && (token.name !== 'resources' || token.prefix !== null)) {
          throw new TranslationError('notResources', `expected <resources> as the root element, not <${qualifiedName(token)}>`, lineOf(token.start));
        }
        const key = entry === null && token.prefix === null ? entryKey(token, depth, group) : null;
        if (key !== null) entry = { key, text: '', first: lineOf(token.start), depth };
        if (depth === 1 && token.prefix === null && (token.name === 'plurals' || token.name === 'string-array') && !token.selfClosing) {
          group = { name: token.name, key: token.attributes.get('name') ?? '', count: 0 };
        }
        if (token.selfClosing && entry?.depth === depth) close(token);
        if (!token.selfClosing) depth++;
      }
    }
  } catch (error) {
    if (!(error instanceof XmlError)) throw error;
    throw new TranslationError('invalidXml', `expected well-formed XML: ${detail(error)}`, error.line);
  }
  return rows;
}

// a row's key for an element that starts one: a string, or an item of the open group, numbered from 1 in a string-array
function entryKey(token, depth, group) {
  if (depth === 1 && token.name === 'string') return token.attributes.get('name') ?? '';
  if (depth !== 2 || group === null || token.name !== 'item') return null;
  group.count++;
  return `${group.key} · ${group.name === 'plurals' ? token.attributes.get('quantity') ?? '' : group.count}`;
}

// Android's quoting and escapes: a text wholly in double quotes keeps its spaces; elsewhere whitespace runs outside quotes are one space, the ends trimmed
function androidText(raw) {
  const text = raw.replace(/^[ \t\r\n]+|[ \t\r\n]+$/g, '');
  const whole = text.length >= 2 && text[0] === '"' && nextQuote(text, 1) === text.length - 1;
  const body = whole ? text.slice(1, -1) : text;
  let result = '';
  let quoted = whole;
  for (let at = 0; at < body.length; at++) {
    const character = body[at];
    if (character === '\\' && at + 1 < body.length) {
      const escape = body[++at];
      if (escape === 'u' && HEX4.test(body.slice(at + 1, at + 5))) {
        result += String.fromCharCode(parseInt(body.slice(at + 1, at + 5), 16));
        at += 4;
      } else {
        result += ANDROID_ESCAPES[escape] ?? escape;
      }
    } else if (!quoted && XML_SPACE.test(character)) {
      result += ' ';
      while (at + 1 < body.length && XML_SPACE.test(body[at + 1])) at++;
    } else {
      if (character === '"') quoted = !quoted;
      result += character;
    }
  }
  return result;
}

function nextQuote(text, from) {
  for (let at = from; at < text.length; at++) {
    if (text[at] === '\\') at++;
    else if (text[at] === '"') return at;
  }
  return -1;
}

// an error's message without its line
function detail(error) {
  return error.message.replace(/ on line \d+$/, '');
}

function qualifiedName(token) {
  return token.prefix === null ? token.name : `${token.prefix}:${token.name}`;
}

// the line from 1 of each offset, for offsets that never decrease
function lineCounter(text) {
  let [line, at] = [1, 0];
  return (offset) => {
    for (let next = text.indexOf('\n', at); next !== -1 && next < offset; next = text.indexOf('\n', next + 1)) {
      line++;
      at = next + 1;
    }
    return line;
  };
}

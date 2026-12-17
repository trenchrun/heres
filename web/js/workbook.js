/** Reads `.xlsx` workbooks into sheets of cell display texts and formulas, within limits on inflated bytes and cells. */

import { entryText, readZip, ZipError } from './zip.js';
import { parseXml, xmlTokens, XmlError } from './xml.js';

/** @typedef {{ text: string, formula: string|null }} WorkbookCell */
/** @typedef {{ number: number, cells: Map<number, WorkbookCell> }} WorkbookRow  cells by column number from 1 */
/** @typedef {{ name: string, sheetId: string, shown: true, rows: WorkbookRow[], columns: number } | { name: string, sheetId: string, shown: false }} Sheet */
/** @typedef {{ sheets: Sheet[] }} Workbook */

/** The most bytes a workbook's parts inflate to, together. */
export const MAX_INFLATED = 100 * 1024 * 1024;
/** The most cells a workbook holds. */
export const MAX_CELLS = 200_000;

const WORKBOOK = 'xl/workbook.xml';
const WORKBOOK_RELATIONSHIPS = 'xl/_rels/workbook.xml.rels';
const GENERAL = { kind: 'general' };
const DATE = { kind: 'date', date: true, time: false };
const TIME = { kind: 'date', date: false, time: true };
const DATE_TIME = { kind: 'date', date: true, time: true };
const BUILT_IN_FORMATS = new Map([
  [9, { kind: 'percent', decimals: 0 }], [10, { kind: 'percent', decimals: 2 }],
  [14, DATE], [15, DATE], [16, DATE], [17, DATE], [18, TIME], [19, TIME], [20, TIME], [21, TIME], [22, DATE_TIME], [45, TIME], [46, TIME], [47, TIME],
]);
// a format code's quoted text, bracketed colors, locales and elapsed units, escaped characters, and padding and fill characters
const LITERALS = /"[^"]*"|\[[^\]]*\]|\\.|[_*]./g;
const ELAPSED = /\[(?:h+|m+|s+)\]/i;
const SECONDS_PER_DAY = 86_400;
const MS_PER_DAY = SECONDS_PER_DAY * 1000;
// day 60 of the 1900 system is Excel's 1900-02-29, which never was: days before it count from 1899-12-31, days after from 1899-12-30
const FALSE_LEAP_DAY = 60;
const EPOCH_1900 = Date.UTC(1899, 11, 31);
const EPOCH_1904 = Date.UTC(1904, 0, 1);
// 9999-12-31 in the 1900 system, the last date Excel shows
const LAST_SERIAL = 2_958_465;
const CELL_REFERENCE = /^\$?([A-Za-z]{1,3})\$?\d+$/;

/** An error reading a workbook: `reason` is the ZipError's or XmlError's, or notWorkbook, tooManyCells or tooLarge; `part` and `line` where known. */
export class WorkbookError extends Error {
  constructor(reason, message, { part = null, line = null } = {}) {
    super(message);
    this.name = 'WorkbookError';
    this.reason = reason;
    this.part = part;
    this.line = line;
  }
}

/** Reads an `.xlsx` file's bytes into its sheets in workbook order; rejects with a WorkbookError naming the reason. */
export async function readWorkbook(bytes) {
  try {
    return await read(bytes);
  } catch (error) {
    if (error instanceof ZipError) throw new WorkbookError(error.reason, error.message, { part: error.entry });
    throw error;
  }
}

/** A column's letters from its number from 1: 1 → A, 27 → AA. */
export function columnLetters(number) {
  let letters = '';
  for (let rest = number; rest > 0; rest = Math.floor((rest - 1) / 26)) letters = String.fromCharCode(65 + ((rest - 1) % 26)) + letters;
  return letters;
}

async function read(bytes) {
  const zip = readZip(bytes);
  if (!zip.entries.has(WORKBOOK)) throw new WorkbookError('notWorkbook', `readWorkbook: expected a part named ${WORKBOOK}`);
  let left = MAX_INFLATED;
  const text = async (part) => {
    const content = await entryText(zip, part, left);
    left -= zip.entries.get(part).size;
    return content;
  };

  const workbook = inPart(WORKBOOK, parseXml, await text(WORKBOOK));
  const relationships = zip.entries.has(WORKBOOK_RELATIONSHIPS)
    ? relationshipsOf(inPart(WORKBOOK_RELATIONSHIPS, parseXml, await text(WORKBOOK_RELATIONSHIPS)))
    : new Map();
  const partOf = (type) => [...relationships.values()].find((relationship) => relationship.type === type)?.target ?? `xl/${type}.xml`;
  const stringsPart = partOf('sharedStrings');
  const stylesPart = partOf('styles');
  const properties = descendants(workbook, 'workbookPr')[0]?.attributes.get('date1904');
  const context = {
    strings: zip.entries.has(stringsPart) ? inPart(stringsPart, sharedStrings, await text(stringsPart)) : [],
    formats: zip.entries.has(stylesPart) ? inPart(stylesPart, styleFormats, await text(stylesPart)) : [],
    date1904: properties === '1' || properties === 'true',
    cells: 0,
  };

  const sheets = [];
  for (const sheet of descendants(workbook, 'sheet')) {
    const name = sheet.attributes.get('name') ?? '';
    const sheetId = sheet.attributes.get('sheetId') ?? '';
    const relationship = relationships.get(relationshipId(sheet));
    if (relationship === undefined) throw new WorkbookError('notWorkbook', `readWorkbook: expected a relationship for the sheet ${JSON.stringify(name)}`);
    if (relationship.type !== 'worksheet') {
      sheets.push({ name, sheetId, shown: false });
      continue;
    }
    const content = await text(relationship.target);
    sheets.push({ name, sheetId, shown: true, ...inPart(relationship.target, worksheet, content, context) });
  }
  return { sheets };
}

function inPart(part, reader, ...values) {
  try {
    return reader(...values);
  } catch (error) {
    if (error instanceof XmlError) throw new WorkbookError(error.reason, `${part}: ${error.message}`, { part, line: error.line });
    throw error;
  }
}

function descendants(element, name, found = []) {
  for (const child of element.children) {
    if (typeof child === 'string') continue;
    if (child.name === name) found.push(child);
    descendants(child, name, found);
  }
  return found;
}

function relationshipId(sheet) {
  // r:id by its local name, since a file may bind the relationships namespace to any prefix
  for (const [name, value] of sheet.attributes) if (name.endsWith(':id')) return value;
  return undefined;
}

function relationshipsOf(root) {
  const relationships = new Map();
  for (const relationship of descendants(root, 'Relationship')) {
    if (relationship.attributes.get('TargetMode') === 'External') continue;
    const type = relationship.attributes.get('Type') ?? '';
    const target = relationship.attributes.get('Target') ?? '';
    relationships.set(relationship.attributes.get('Id'), { type: type.slice(type.lastIndexOf('/') + 1), target: partName(target) });
  }
  return relationships;
}

function partName(target) {
  const segments = target.startsWith('/') ? [] : ['xl'];
  for (const segment of target.split('/')) {
    if (segment === '..') segments.pop();
    else if (segment !== '' && segment !== '.') segments.push(segment);
  }
  return segments.join('/');
}

function sharedStrings(text) {
  const strings = [];
  let current = null;
  let phonetic = false;
  let capturing = false;
  for (const token of xmlTokens(text)) {
    if (token.type === 'text') {
      if (capturing) current += token.text;
    } else if (token.type === 'open') {
      if (token.name === 'si') {
        if (token.selfClosing) strings.push('');
        else current = '';
      } else if (token.name === 'rPh') phonetic = !token.selfClosing;
      else if (token.name === 't') capturing = current !== null && !phonetic && !token.selfClosing;
    } else if (token.name === 't') capturing = false;
    else if (token.name === 'rPh') phonetic = false;
    else if (token.name === 'si') {
      strings.push(current);
      current = null;
    }
  }
  return strings;
}

function styleFormats(text) {
  const root = parseXml(text);
  const codes = new Map(descendants(root, 'numFmt').map((format) => [Number(format.attributes.get('numFmtId')), format.attributes.get('formatCode') ?? '']));
  const cellStyles = descendants(root, 'cellXfs')[0];
  if (cellStyles === undefined) return [];
  return descendants(cellStyles, 'xf').map((style) => {
    const id = Number(style.attributes.get('numFmtId') ?? 0);
    return BUILT_IN_FORMATS.get(id) ?? (codes.has(id) ? customFormat(codes.get(id)) : GENERAL);
  });
}

function customFormat(code) {
  const section = code.split(';')[0];
  const bare = section.replace(LITERALS, '');
  const time = /[hs]/i.test(bare) || ELAPSED.test(section);
  if (/[yd]/i.test(bare) || (!time && /m/i.test(bare))) return { kind: 'date', date: true, time };
  if (time) return TIME;
  if (bare.includes('%')) return { kind: 'percent', decimals: bare.match(/\.([0#?]+)/)?.[1].length ?? 0 };
  return GENERAL;
}

function worksheet(text, context) {
  const rows = [];
  let columns = 0;
  let inData = false;
  let row = null;
  let rowNumber = 0;
  let column = 0;
  let cell = null;
  let capture = null;
  let buffer = '';
  let phonetic = false;

  const finishCell = () => {
    const done = cellOf(cell, context);
    cell = null;
    if (done === null) return;
    if (++context.cells > MAX_CELLS) throw new WorkbookError('tooManyCells', `readWorkbook: expected at most ${MAX_CELLS} cells`);
    row.cells.set(column, done);
    if (column > columns) columns = column;
  };
  const finishRow = () => {
    if (row.cells.size > 0) rows.push(row);
    row = null;
  };

  for (const token of xmlTokens(text)) {
    if (token.type === 'text') {
      if (capture !== null) buffer += token.text;
      continue;
    }
    const { name } = token;
    if (token.type === 'open') {
      if (name === 'sheetData') inData = !token.selfClosing;
      else if (!inData) continue;
      else if (name === 'row') {
        const number = Number(token.attributes.get('r'));
        rowNumber = Number.isInteger(number) && number > 0 ? number : rowNumber + 1;
        row = { number: rowNumber, cells: new Map() };
        column = 0;
        if (token.selfClosing) finishRow();
      } else if (name === 'c' && row !== null) {
        const reference = CELL_REFERENCE.exec(token.attributes.get('r') ?? '');
        column = reference === null ? column + 1 : columnNumber(reference[1]);
        cell = { type: token.attributes.get('t') ?? 'n', style: Number(token.attributes.get('s') ?? 0), value: null, formula: null, inline: '' };
        if (token.selfClosing) finishCell();
      } else if (cell !== null && (name === 'v' || name === 'f' || (name === 't' && !phonetic))) {
        if (token.selfClosing) keep(cell, name, '');
        else {
          capture = name;
          buffer = '';
        }
      } else if (name === 'rPh') phonetic = !token.selfClosing;
    } else if (name === capture) {
      keep(cell, capture, buffer);
      capture = null;
    } else if (name === 'rPh') phonetic = false;
    else if (name === 'c' && cell !== null) finishCell();
    else if (name === 'row' && row !== null) finishRow();
    else if (name === 'sheetData') inData = false;
  }
  return { rows, columns };
}

function keep(cell, capture, text) {
  if (capture === 'v') cell.value = text;
  else if (capture === 'f') cell.formula = text === '' ? null : text;
  else cell.inline += text;
}

function cellOf(cell, { strings, formats, date1904 }) {
  const { value, formula } = cell;
  let text;
  if (cell.type === 'inlineStr') text = cell.inline;
  else if (value === null) text = formula === null ? '' : `=${formula}`;
  else if (cell.type === 's') text = strings[Number(value)] ?? value;
  else if (cell.type === 'str' || cell.type === 'e' || cell.type === 'd') text = value;
  else if (cell.type === 'b') text = value.trim() === '1' ? 'TRUE' : 'FALSE';
  else text = numberText(value, formats[cell.style] ?? GENERAL, date1904);
  return text === '' && formula === null ? null : { text, formula };
}

function numberText(raw, format, date1904) {
  const value = Number(raw);
  if (raw.trim() === '' || !Number.isFinite(value)) return raw;
  if (format.kind === 'date' && value >= 0 && value <= LAST_SERIAL) return dateText(value, format, date1904);
  if (format.kind === 'percent') return `${(value * 100).toFixed(format.decimals)}%`;
  return String(Number(value.toPrecision(15)));
}

function dateText(serial, { date, time }, date1904) {
  let days = Math.floor(serial);
  let seconds = Math.round((serial - days) * SECONDS_PER_DAY);
  if (seconds === SECONDS_PER_DAY) {
    days++;
    seconds = 0;
  }
  const parts = [];
  if (date) parts.push(calendarDate(days, date1904));
  if (time) parts.push([Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60].map((part) => String(part).padStart(2, '0')).join(':'));
  return parts.join(' ');
}

function calendarDate(days, date1904) {
  if (date1904) return new Date(EPOCH_1904 + days * MS_PER_DAY).toISOString().slice(0, 10);
  if (days === FALSE_LEAP_DAY) return '1900-02-29';
  return new Date(EPOCH_1900 + (days > FALSE_LEAP_DAY ? days - 1 : days) * MS_PER_DAY).toISOString().slice(0, 10);
}

function columnNumber(letters) {
  let number = 0;
  for (let index = 0; index < letters.length; index++) number = number * 26 + (letters.charCodeAt(index) & 0x1f);
  return number;
}

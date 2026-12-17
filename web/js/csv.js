/** Reads CSV and TSV texts into records with their lines, as RFC 4180 quotes them, and picks a file's delimiter. */

/** @typedef {{ number: number, cells: string[], lines: [number, number] }} CsvRecord   number from 1, lines from 1 */

const TAB_SEPARATED = /\.(tsv|tab)$/i;
const QUOTE = 34;
const LINE_FEED = 10;
const CARRIAGE_RETURN = 13;

/** A CSV or TSV text that can't be read: `reason` is unclosedQuote or textAfterQuote, `line` from 1. */
export class CsvError extends Error {
  constructor(reason, message, line) {
    super(`${message} on line ${line}`);
    this.name = 'CsvError';
    this.reason = reason;
    this.line = line;
  }
}

/** A table file side's delimiter: a tab for tsv and tab, else a comma, or a semicolon when the first record has more semicolons than commas outside quotes. */
export function csvDelimiter(path, text) {
  if (TAB_SEPARATED.test(path)) return '\t';
  let [commas, semicolons, quoted] = [0, 0, false];
  for (const character of text) {
    if (character === '"') quoted = !quoted;
    else if (quoted) continue;
    else if (character === '\n') break;
    else if (character === ',') commas++;
    else if (character === ';') semicolons++;
  }
  return semicolons > commas ? ';' : ',';
}

/** Parses a CSV or TSV text into its records; throws a CsvError with the reason and line for an unclosed quote or text after a closing quote. */
export function parseCsv(text, delimiter) {
  const separator = delimiter.charCodeAt(0);
  const records = [];
  const length = text.length;
  let at = text.charCodeAt(0) === 0xfeff ? 1 : 0;
  let line = 1;
  // the length of the line break at `index`, 0 for none
  const breakAt = (index) => {
    const code = text.charCodeAt(index);
    if (code === LINE_FEED) return 1;
    return code === CARRIAGE_RETURN && text.charCodeAt(index + 1) === LINE_FEED ? 2 : 0;
  };

  while (at < length) {
    const blank = breakAt(at);
    if (blank > 0) {
      at += blank;
      line++;
      continue;
    }
    const first = line;
    const cells = [];
    let ended = false;
    while (!ended) {
      let value;
      if (text.charCodeAt(at) === QUOTE) {
        const opened = line;
        value = '';
        let start = at + 1;
        for (;;) {
          const close = text.indexOf('"', start);
          if (close === -1) throw new CsvError('unclosedQuote', 'parseCsv: expected a closing quote for the field opened', opened);
          for (let index = start; index < close; index++) if (text.charCodeAt(index) === LINE_FEED) line++;
          value += text.slice(start, close + (text.charCodeAt(close + 1) === QUOTE ? 1 : 0));
          start = close + 2;
          if (text.charCodeAt(close + 1) !== QUOTE) break;
        }
        at = start - 1;
        if (at < length && text.charCodeAt(at) !== separator && breakAt(at) === 0) {
          throw new CsvError('textAfterQuote', 'parseCsv: expected a delimiter or a line break after a closing quote', line);
        }
      } else {
        let end = at;
        while (end < length && text.charCodeAt(end) !== separator && text.charCodeAt(end) !== LINE_FEED) end++;
        value = text.slice(at, breakAt(end - 1) === 2 && end > at ? end - 1 : end);
        at = end;
      }
      cells.push(value);
      if (at < length && text.charCodeAt(at) === separator) at++;
      else ended = true;
    }
    records.push({ number: records.length + 1, cells, lines: [first, line] });
    const end = breakAt(at);
    if (end > 0) {
      at += end;
      line++;
    }
  }
  return records;
}

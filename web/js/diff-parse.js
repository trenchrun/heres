/** Parses git's patch output into files with their paths, modes, binary and submodule flags, and hunks. */

/** @typedef {{ kind: ' '|'-'|'+', text: string, oldLine: number|null, newLine: number|null, noNewline: boolean }} Line */
/** @typedef {{ header: string, oldStart: number, oldCount: number, newStart: number, newCount: number, lines: Line[] }} Hunk */
/** @typedef {{ oldPath: string|null, newPath: string|null, oldMode: string|null, newMode: string|null,
               binary: boolean, submodule: boolean, hunks: Hunk[] }} FilePatch */

const FILE_HEADER = 'diff --git ';
const HUNK_HEADER = /^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(?: .*)?$/;
const INDEX_LINE = /^index [0-9a-f]+\.\.[0-9a-f]+(?: (\d{6}))?$/;
const MODE_LINE = /^(old mode|new mode|new file mode|deleted file mode) (\d{6})$/;
const PATH_LINE = /^(rename from|rename to|copy from|copy to|---|\+\+\+) (.+)$/;
const SCORE_LINE = /^(similarity|dissimilarity) index \d+%$/;
const BINARY_LINE = /^Binary files .+ differ$/;
const SUBMODULE_MODE = '160000';
const ESCAPES = { a: '\x07', b: '\b', t: '\t', n: '\n', v: '\v', f: '\f', r: '\r', '"': '"', '\\': '\\' };
const utf8 = new TextDecoder();

/** Reads every file of a `git diff` patch with its extended header lines and hunks. */
export function parsePatch(text) {
  const lines = text === '' ? [] : text.split('\n');
  if (lines.length > 0 && lines.pop() !== '') throw malformed('output ending in a newline');
  const reader = { lines, at: 0, peek: () => lines[reader.at] };
  const files = [];
  while (reader.at < lines.length) files.push(readFile(reader));
  return files;
}

/** Returns the file of a patch whose new path is the path, else the deletion of the path, else null. */
export function findPatch(files, path) {
  return files.find((file) => file.newPath === path) ?? files.find((file) => file.newPath === null && file.oldPath === path) ?? null;
}

function readFile(reader) {
  const header = reader.lines[reader.at++];
  if (!header.startsWith(FILE_HEADER)) throw malformed(`a "diff --git" header, got ${JSON.stringify(header)}`);
  const [oldName, newName] = headerPaths(header.slice(FILE_HEADER.length));
  const file = {
    oldPath: withoutPrefix(oldName, 'a/'),
    newPath: withoutPrefix(newName, 'b/'),
    oldMode: null,
    newMode: null,
    binary: false,
    submodule: false,
    hunks: [],
  };
  let indexMode = null;
  for (let line = reader.peek(); line !== undefined && !line.startsWith(FILE_HEADER) && !line.startsWith('@@'); line = reader.peek()) {
    reader.at++;
    let match;
    if ((match = MODE_LINE.exec(line))) {
      const [, kind, mode] = match;
      if (kind === 'old mode' || kind === 'deleted file mode') file.oldMode = mode;
      if (kind === 'new mode' || kind === 'new file mode') file.newMode = mode;
      if (kind === 'new file mode') file.oldPath = null;
      if (kind === 'deleted file mode') file.newPath = null;
    } else if ((match = PATH_LINE.exec(line))) {
      const [, kind, name] = match;
      if (kind === 'rename from' || kind === 'copy from') file.oldPath = pathToken(name);
      if (kind === 'rename to' || kind === 'copy to') file.newPath = pathToken(name);
      if (kind === '---') file.oldPath = sidePath(name, 'a/');
      if (kind === '+++') file.newPath = sidePath(name, 'b/');
    } else if ((match = INDEX_LINE.exec(line))) {
      indexMode = match[1] ?? null;
    } else if (BINARY_LINE.test(line)) {
      file.binary = true;
    } else if (!SCORE_LINE.test(line)) {
      throw malformed(`a patch header line, got ${JSON.stringify(line)}`);
    }
  }
  // the index line carries the mode only when both sides exist and share it
  if (indexMode !== null) {
    file.oldMode ??= indexMode;
    file.newMode ??= indexMode;
  }
  file.submodule = file.oldMode === SUBMODULE_MODE || file.newMode === SUBMODULE_MODE;
  while (reader.peek()?.startsWith('@@')) file.hunks.push(readHunk(reader));
  const next = reader.peek();
  if (next !== undefined && !next.startsWith(FILE_HEADER)) {
    throw malformed(`a hunk header or a "diff --git" header, got ${JSON.stringify(next)}`);
  }
  return file;
}

function readHunk(reader) {
  const header = reader.lines[reader.at++];
  const match = HUNK_HEADER.exec(header);
  if (!match) throw malformed(`a hunk header "@@ -<start>[,<count>] +<start>[,<count>] @@", got ${JSON.stringify(header)}`);
  const [oldStart, oldCount, newStart, newCount] = [match[1], match[2] ?? '1', match[3], match[4] ?? '1'].map(Number);
  const hunk = { header, oldStart, oldCount, newStart, newCount, lines: [] };
  let [oldLeft, newLeft, oldLine, newLine] = [oldCount, newCount, oldStart, newStart];
  for (;;) {
    const line = reader.peek();
    if (line?.startsWith('\\') && hunk.lines.length > 0) {
      hunk.lines.at(-1).noNewline = true;
      reader.at++;
      continue;
    }
    if (oldLeft === 0 && newLeft === 0) break;
    const kind = line?.[0];
    const fits = (kind === ' ' && oldLeft > 0 && newLeft > 0) || (kind === '-' && oldLeft > 0) || (kind === '+' && newLeft > 0);
    if (!fits) throw malformed(`${oldLeft} more old and ${newLeft} more new lines in hunk ${JSON.stringify(header)}`);
    reader.at++;
    hunk.lines.push({
      kind,
      text: line.slice(1),
      oldLine: kind === '+' ? null : oldLine++,
      newLine: kind === '-' ? null : newLine++,
      noNewline: false,
    });
    if (kind !== '+') oldLeft--;
    if (kind !== '-') newLeft--;
  }
  const next = reader.peek();
  if (next !== undefined && /^[ +-]/.test(next)) {
    throw malformed(`${oldCount} old and ${newCount} new lines in hunk ${JSON.stringify(header)}, got more`);
  }
  return hunk;
}

// unquoted names are ambiguous when they hold " b/"; a rename's or copy's header lines then give the exact paths
function headerPaths(text) {
  if (text.startsWith('"')) {
    const { value, end } = readQuoted(text, 0);
    if (text[end] !== ' ') throw malformed(`a space after the first path of "diff --git ${text}"`);
    return [value, pathToken(text.slice(end + 1))];
  }
  const quoted = text.indexOf(' "');
  if (quoted !== -1) return [text.slice(0, quoted), pathToken(text.slice(quoted + 1))];
  const half = (text.length - 1) / 2;
  if (Number.isInteger(half) && text[half] === ' ' && text.slice(2, half) === text.slice(half + 3)) {
    return [text.slice(0, half), text.slice(half + 1)];
  }
  const split = text.indexOf(' b/');
  if (split === -1) throw malformed(`two paths in "diff --git ${text}"`);
  return [text.slice(0, split), text.slice(split + 1)];
}

function sidePath(name, prefix) {
  // git ends an unquoted name that holds a space with a tab
  const trimmed = name.endsWith('\t') ? name.slice(0, -1) : name;
  return trimmed === '/dev/null' ? null : withoutPrefix(pathToken(trimmed), prefix);
}

function pathToken(text) {
  if (!text.startsWith('"')) return text;
  const { value, end } = readQuoted(text, 0);
  if (end !== text.length) throw malformed(`a quoted path, got ${JSON.stringify(text)}`);
  return value;
}

// git quotes a name holding a control character, a quote or a backslash, with C escapes and octal bytes
function readQuoted(text, start) {
  let value = '';
  let bytes = [];
  const flush = () => {
    if (bytes.length > 0) value += utf8.decode(new Uint8Array(bytes));
    bytes = [];
  };
  for (let at = start + 1; at < text.length; at++) {
    if (text[at] === '"') {
      flush();
      return { value, end: at + 1 };
    }
    if (text[at] !== '\\') {
      flush();
      value += text[at];
      continue;
    }
    const octal = /^[0-7]{3}/.exec(text.slice(at + 1, at + 4));
    if (octal) {
      bytes.push(parseInt(octal[0], 8));
      at += 3;
      continue;
    }
    const escape = ESCAPES[text[at + 1]];
    if (escape === undefined) throw malformed(`a C escape in the quoted path ${text}`);
    flush();
    value += escape;
    at += 1;
  }
  throw malformed(`a closing quote in the quoted path ${text}`);
}

function withoutPrefix(path, prefix) {
  if (!path.startsWith(prefix)) throw malformed(`a path starting with ${prefix}, got ${JSON.stringify(path)}`);
  return path.slice(prefix.length);
}

function malformed(expected) {
  return new Error(`parsePatch: expected ${expected}`);
}

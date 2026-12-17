/** Word-level changes within a hunk: tokens, their shortest edit script, and the pairing of removed and added lines. */

/** @typedef {import('./diff-parse.js').Hunk} Hunk */
/** @typedef {[number, number]} Range */

const TOKEN = /[\p{L}\p{N}\p{M}_]+|\s+|[^]/gu;
/** The share of characters two texts must keep to be paired, as `pairLines` uses it. */
export const MIN_SIMILARITY = 0.4;
const MAX_LINE_LENGTH = 1000;
const MAX_BLOCK_LINES = 200;

/** Splits text into runs of letters, digits and underscores, runs of whitespace, and single other characters. */
export function tokenize(text) {
  return text.match(TOKEN) ?? [];
}

/** Returns the character ranges of the tokens each side changes, and the share of characters both sides keep. */
export function diffTokens(oldText, newText) {
  const oldTokens = tokenize(oldText);
  const newTokens = tokenize(newText);
  const { removed, added } = editScript(oldTokens, newTokens);
  let unchanged = 0;
  oldTokens.forEach((token, index) => {
    if (!removed[index]) unchanged += token.length;
  });
  const total = oldText.length + newText.length;
  return { old: ranges(oldTokens, removed), new: ranges(newTokens, added), similarity: total === 0 ? 1 : (2 * unchanged) / total };
}

/** Splits two texts into ordered equal, delete and insert segments from their token diff, with each segment's offsets on its side. */
export function editSegments(oldText, newText) {
  const oldTokens = tokenize(oldText);
  const newTokens = tokenize(newText);
  const { removed, added } = editScript(oldTokens, newTokens);
  const segments = [];
  const extend = (op, side, length) => {
    const last = segments.at(-1);
    const at = { old: oldOffset, new: newOffset };
    if (last?.op === op) {
      for (const name of side) last[name][1] += length;
    } else {
      segments.push({ op, ...Object.fromEntries(side.map((name) => [name, [at[name], at[name] + length]])) });
    }
  };
  let [i, j, oldOffset, newOffset] = [0, 0, 0, 0];
  while (i < oldTokens.length || j < newTokens.length) {
    if (i < oldTokens.length && removed[i]) {
      extend('delete', ['old'], oldTokens[i].length);
      oldOffset += oldTokens[i++].length;
    } else if (j < newTokens.length && added[j]) {
      extend('insert', ['new'], newTokens[j].length);
      newOffset += newTokens[j++].length;
    } else {
      extend('equal', ['old', 'new'], oldTokens[i].length);
      oldOffset += oldTokens[i++].length;
      newOffset += newTokens[j++].length;
    }
  }
  return segments;
}

/** Pairs each change block's k-th removed line with its k-th added line, by line index, with the word ranges to highlight. */
export function pairLines(hunk) {
  const { lines } = hunk;
  const pairs = new Map();
  let at = 0;
  while (at < lines.length) {
    if (lines[at].kind !== '-') {
      at++;
      continue;
    }
    const removedStart = at;
    while (at < lines.length && lines[at].kind === '-') at++;
    const addedStart = at;
    while (at < lines.length && lines[at].kind === '+') at++;
    const pairCount = Math.min(addedStart - removedStart, at - addedStart);
    const highlight = at - removedStart <= MAX_BLOCK_LINES;
    for (let k = 0; k < pairCount; k++) {
      const [left, right] = [removedStart + k, addedStart + k];
      const words = highlight ? wordRanges(lines[left].text, lines[right].text) : null;
      pairs.set(left, { pair: right, ranges: words?.old ?? [] });
      pairs.set(right, { pair: left, ranges: words?.new ?? [] });
    }
  }
  return pairs;
}

function wordRanges(oldText, newText) {
  if (oldText.length > MAX_LINE_LENGTH || newText.length > MAX_LINE_LENGTH) return null;
  const words = diffTokens(oldText, newText);
  return words.similarity < MIN_SIMILARITY ? null : words;
}

function ranges(tokens, changed) {
  const result = [];
  let offset = 0;
  tokens.forEach((token, index) => {
    const end = offset + token.length;
    if (changed[index]) {
      const last = result.at(-1);
      if (last?.[1] === offset) last[1] = end;
      else result.push([offset, end]);
    }
    offset = end;
  });
  return result;
}

/** Flags the items a shortest edit script removes from `a` and adds from `b`, comparing with ===; null when it needs more than `maxEdits` edits. */
export function editScript(a, b, maxEdits = Infinity) {
  const removed = new Uint8Array(a.length);
  const added = new Uint8Array(b.length);
  let start = 0;
  while (start < a.length && start < b.length && a[start] === b[start]) start++;
  let endA = a.length;
  let endB = b.length;
  while (endA > start && endB > start && a[endA - 1] === b[endB - 1]) {
    endA--;
    endB--;
  }
  const onRemove = (index) => (removed[start + index] = 1);
  const onAdd = (index) => (added[start + index] = 1);
  return myers(a.slice(start, endA), b.slice(start, endB), maxEdits, onRemove, onAdd) ? { removed, added } : null;
}

// Myers' O((N+M)D) greedy search; each step keeps the furthest x per diagonal k, then the path is traced back; false past maxEdits
function myers(a, b, maxEdits, onRemove, onAdd) {
  const n = a.length;
  const m = b.length;
  const trace = [];
  let v = new Int32Array(3);
  for (let d = 0; ; d++) {
    if (d > maxEdits) return false;
    // v holds step d - 1's diagonals -d-1 to d+1 at index k + d + 1; next is laid out the same way for step d + 1
    const next = new Int32Array(2 * d + 5);
    let done = false;
    for (let k = -d; k <= d; k += 2) {
      const down = k === -d || (k !== d && v[k - 1 + d + 1] < v[k + 1 + d + 1]);
      let x = down ? v[k + 1 + d + 1] : v[k - 1 + d + 1] + 1;
      let y = x - k;
      while (x < n && y < m && a[x] === b[y]) {
        x++;
        y++;
      }
      next[k + d + 2] = x;
      if (x >= n && y >= m) done = true;
    }
    trace.push(v);
    v = next;
    if (done) break;
  }

  let [x, y] = [n, m];
  for (let d = trace.length - 1; d >= 0; d--) {
    const previous = trace[d];
    const k = x - y;
    const down = k === -d || (k !== d && previous[k - 1 + d + 1] < previous[k + 1 + d + 1]);
    const previousK = down ? k + 1 : k - 1;
    const previousX = previous[previousK + d + 1];
    const previousY = previousX - previousK;
    while (x > previousX && y > previousY) {
      x--;
      y--;
    }
    if (d > 0) {
      if (down) onAdd(previousY);
      else onRemove(previousX);
    }
    [x, y] = [previousX, previousY];
  }
  return true;
}

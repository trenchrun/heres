/** Maps between the diff view's selected rows and diff lines: the selection report's lines and the line range they name, and a line target's row positions. */

const MAX_LINES = 400;

/** Builds the report's lines from the positions of the selected diff lines: deduplicated, in file order, at most 400. */
export function selectedLines(file, positions) {
  const unique = new Map();
  for (const { hunk, index } of positions) unique.set(`${hunk}:${index}`, { hunk, index });
  const ordered = [...unique.values()].sort((a, b) => a.hunk - b.hunk || a.index - b.index);
  const lines = ordered.slice(0, MAX_LINES).map(({ hunk, index }) => {
    const line = file.hunks[hunk]?.lines[index];
    if (line === undefined) throw new Error(`No diff line at hunk ${hunk}, line ${index}: expected a position in the shown file.`);
    return { kind: line.kind, old: line.oldLine, new: line.newLine, text: line.text };
  });
  return { lines, truncated: ordered.length > MAX_LINES };
}

/** The side and first and last line numbers that selected diff lines name, as comments and links take them; null without a number on that side. */
export function lineRange(lines, column) {
  // the split layout's column, else the new side unless every line is a removed one
  const side = column ?? (lines.some((line) => line.new !== null) ? 'new' : 'old');
  const numbers = lines.map((line) => line[side]).filter((number) => number !== null);
  return numbers.length === 0 ? null : { side, start: numbers[0], end: numbers.at(-1) };
}

/** Finds the shown rows a line target names: the positions of its lines in file order, and whether all, some or none are shown. */
export function targetPositions(file, { side, start, end }) {
  const number = side === 'old' ? 'oldLine' : 'newLine';
  const positions = [];
  file.hunks.forEach((hunk, at) =>
    hunk.lines.forEach((line, index) => {
      if (line[number] !== null && line[number] >= start && line[number] <= end) positions.push({ hunk: at, index });
    }),
  );
  const shown = positions.length === 0 ? 'none' : positions.length === end - start + 1 ? 'all' : 'some';
  return { positions, shown };
}

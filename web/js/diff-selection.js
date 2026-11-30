/** The diff lines selected in the diff view, as the selection report sends them. */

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

/** The log's column widths: the stored preference, the widths for the available space, and dragging a border between two columns. */

/** The fixed columns' default widths in CSS pixels: today's 10rem, 8.5rem and 4.6rem. */
export const DEFAULT_COLUMNS = { author: 160, date: 136, hash: 74 };

const MINIMUMS = { subject: 120, author: 48, date: 64, hash: 48 };
const FIXED = ['author', 'date', 'hash'];
const ORDER = ['subject', ...FIXED];

/** The stored widths with each missing, non-finite or non-positive value replaced by its default and each value under its minimum raised to it. */
export function storedColumns(value) {
  const width = (key) => {
    const stored = value?.[key];
    return typeof stored === 'number' && Number.isFinite(stored) && stored > 0 ? Math.max(stored, MINIMUMS[key]) : DEFAULT_COLUMNS[key];
  };
  return { author: width('author'), date: width('date'), hash: width('hash') };
}

/** Every column's width when the four columns share `available` pixels (gaps and padding already taken off). */
export function columnWidths(stored, available) {
  const room = available - MINIMUMS.subject;
  const widths = { author: stored.author, date: stored.date, hash: stored.hash };
  let shrinking = sum(widths, FIXED) > room ? FIXED : [];
  // each pass shares the room left by the columns at their minimum among the others, in proportion to their stored widths
  while (shrinking.length > 0) {
    const left = room - sum(MINIMUMS, FIXED.filter((key) => !shrinking.includes(key)));
    const total = sum(stored, shrinking);
    const under = shrinking.filter((key) => (stored[key] * left) / total < MINIMUMS[key]);
    if (under.length === 0) {
      for (const key of shrinking) widths[key] = (stored[key] * left) / total;
      break;
    }
    for (const key of under) widths[key] = MINIMUMS[key];
    shrinking = shrinking.filter((key) => !under.includes(key));
  }
  return { subject: Math.max(MINIMUMS.subject, available - sum(widths, FIXED)), ...widths };
}

/** The stored widths after border `index` (0 Subject|Author, 1 Author|Date, 2 Date|Hash) moves `delta` pixels from where a drag started. */
export function dragBorder(stored, available, index, delta) {
  const shown = columnWidths(stored, available);
  const [left, right] = [ORDER[index], ORDER[index + 1]];
  const moved = Math.min(Math.max(delta, MINIMUMS[left] - shown[left]), shown[right] - MINIMUMS[right]);
  shown[left] += moved;
  shown[right] -= moved;
  return { author: shown.author, date: shown.date, hash: shown.hash };
}

function sum(widths, keys) {
  return keys.reduce((total, key) => total + widths[key], 0);
}

/** Decisions for the pictures the user adds to comments: the mark a drag draws, where it shows, when its outline is written, and which files go. */

/** @typedef {{ x: number, y: number, width: number, height: number }} Rect */
/** @typedef {{ source: string, width: number, height: number, rect: Rect | null, path: string | null }} Picture
             source: the unmarked PNG; rect: the mark, in its pixels; path: the file agents read, null while a mark waits for its outlined copy */

/** The distance in CSS px a drag needs on either axis to draw a mark. */
export const MIN_DRAG = 8;

/** The mark a drag draws, in the picture's pixels; null for a click. Points are CSS px in the shown box, whose size is `shown`. */
export function markFromDrag(start, end, shown, size) {
  const across = span(start.x, end.x, shown.width, size.width);
  const down = span(start.y, end.y, shown.height, size.height);
  if (across.distance < MIN_DRAG && down.distance < MIN_DRAG) return null;
  return { x: across.from, y: down.from, width: across.length, height: down.length };
}

/** The mark's box over its picture, in percent of the picture's width and height: { left, top, width, height }. */
export function markBox(rect, size) {
  const percent = (part, whole) => (100 * part) / whole;
  return {
    left: percent(rect.x, size.width),
    top: percent(rect.y, size.height),
    width: percent(rect.width, size.width),
    height: percent(rect.height, size.height),
  };
}

/** An added picture: the reply of `importPicture` or `choosePicture`, without a mark. */
export function addedPicture({ path, width, height }) {
  return { source: path, width, height, rect: null, path };
}

/** The picture with `rect` as its mark, or none for null; a new mark waits for its outlined copy. */
export function withMark(picture, rect) {
  if (sameMark(picture.rect, rect)) return picture;
  return { ...picture, rect, path: rect === null ? picture.source : null };
}

/** The picture once its outlined copy is written at `path`. */
export function withOutline(picture, path) {
  return { ...picture, path };
}

/** Whether saving must first write the outlined copy. */
export function needsOutline(picture) {
  return picture !== null && picture.rect !== null && picture.path === null;
}

/** Whether two pictures, either null, are the same file with the same mark. */
export function samePicture(a, b) {
  if (a === null || b === null) return a === b;
  return a.source === b.source && sameMark(a.rect, b.rect);
}

/** A picture's files: its source and its outlined copy; none for null. */
export function pictureFiles(picture) {
  if (picture === null) return [];
  return picture.path === null || picture.path === picture.source ? [picture.source] : [picture.source, picture.path];
}

/** The files to discard when an editor closes: those it wrote and its comment's old picture's, less the saved picture's. */
export function editorDiscards({ before, after, written }) {
  const kept = new Set(pictureFiles(after));
  return [...new Set([...written, ...pictureFiles(before)])].filter((path) => !kept.has(path));
}

function span(start, end, shown, size) {
  const [low, high] = [start, end].map((at) => Math.min(Math.max(at, 0), shown)).sort((a, b) => a - b);
  // a drag along the far edge takes the picture's last pixel
  const from = Math.min(Math.floor((low * size) / shown), size - 1);
  const to = Math.min(Math.ceil((high * size) / shown), size);
  return { distance: high - low, from, length: Math.max(to - from, 1) };
}

function sameMark(a, b) {
  if (a === null || b === null) return a === b;
  return ['x', 'y', 'width', 'height'].every((key) => a[key] === b[key]);
}

/** Text selected in a file view's units (`[data-unit]`), as the runs `unit-comments.js` turns into a comment's fields. */

const NOT_TEXT = [
  'button, img, svg, canvas, input, textarea, select',
  '.diff-notes, .comment-editor, .unit-controls',
  '.notebook-label, .notebook-compare, .notebook-unshown, .settings-file-mark, .settings-file-rest',
  '.slides-label, .slides-notes-label, .pdf-label, .pdf-holder',
  '.diff-gutter, .diff-sign, .diff-eof',
  '.prose-mark, .prose-image, .prose-placeholder, .prose-code-info, .prose-change-actions',
].join(', ');
const DELETED = 'del, .prose-delete, .diff-del, [data-deleted]';
const BLOCKS = new Set(['DIV', 'P', 'PRE', 'LI', 'UL', 'OL', 'TABLE', 'TR', 'TD', 'TH', 'BLOCKQUOTE', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BR']);

/** The selection's text in `root`'s units (`[data-unit]`), in document order, deleted text marked, and its rectangle in the page's viewport; null for none. */
export function selectedUnitRuns(root) {
  const selection = document.getSelection();
  if (selection === null || selection.isCollapsed) return null;
  const runs = [];
  const rects = [];
  for (let at = 0; at < selection.rangeCount; at++) {
    const range = selection.getRangeAt(at);
    if (!range.intersectsNode(root)) continue;
    rects.push(...range.getClientRects());
    for (const unit of root.querySelectorAll('[data-unit]')) {
      if (!range.intersectsNode(unit)) continue;
      const item = Number(unit.dataset.unit);
      eachText(unit, unit.hasAttribute('data-unit-removed'), ({ node, gap, deleted }) => {
        if (!range.intersectsNode(node)) return;
        const text = gap ?? node.data.slice(node === range.startContainer ? range.startOffset : 0, node === range.endContainer ? range.endOffset : undefined);
        if (text === '') return;
        const last = runs.at(-1);
        if (last?.item === item && last.deleted === deleted) last.text += text;
        else runs.push({ item, deleted, text });
      });
    }
  }
  const shown = rects.filter((rect) => rect.width > 0 || rect.height > 0);
  if (runs.length === 0 || shown.length === 0) return null;
  const [left, top] = [Math.min(...shown.map((rect) => rect.left)), Math.min(...shown.map((rect) => rect.top))];
  const [right, bottom] = [Math.max(...shown.map((rect) => rect.right)), Math.max(...shown.map((rect) => rect.bottom))];
  return { runs, rect: { x: left, y: top, width: right - left, height: bottom - top } };
}

// visits a unit's text nodes in document order, with a space before each block or row
function eachText(node, deleted, visit) {
  for (const child of node.childNodes) {
    if (child.nodeType === Node.TEXT_NODE) {
      visit({ node: child, deleted });
      continue;
    }
    if (child.nodeType !== Node.ELEMENT_NODE || child.matches(NOT_TEXT)) continue;
    if (BLOCKS.has(child.tagName)) visit({ gap: ' ', node: child, deleted });
    eachText(child, deleted || child.matches(DELETED), visit);
  }
}

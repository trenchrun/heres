/** The window's draggable splits: the log against the details and files, and the top panes against the diff. */

const DEFAULT_SPLITS = { log: 0.58, top: 0.55 };
// the details' share of the height above the diff; the files take the rest
const DETAILS_SHARE = 0.42;
const MIN_LOG = 260;
const MIN_SIDE = 260;
const MIN_TOP = 180;
const MIN_DIFF = 120;

/** Lays out the panes in a grid with a splitter on each split; `onChange` gets the splits as fractions once a drag ends. */
export function createPanes(root, { onChange = () => {} } = {}) {
  let splits = { ...DEFAULT_SPLITS };
  const vertical = splitter('vertical', 'log', MIN_LOG, MIN_SIDE);
  const horizontal = splitter('horizontal', 'top', MIN_TOP, MIN_DIFF);
  root.append(vertical, horizontal);

  function layout() {
    const { width, height } = root.getBoundingClientRect();
    const log = clamp(splits.log, width, MIN_LOG, MIN_SIDE);
    const top = clamp(splits.top, height, MIN_TOP, MIN_DIFF);
    root.style.gridTemplateColumns = `minmax(0, ${log}fr) minmax(0, ${1 - log}fr)`;
    root.style.gridTemplateRows = `minmax(0, ${top * DETAILS_SHARE}fr) minmax(0, ${top * (1 - DETAILS_SHARE)}fr) minmax(0, ${1 - top}fr)`;
    // the one scroll or the Website view beside the history leaves the top and bottom split unused
    const fullHeight = root.classList.contains('what-changed') || root.classList.contains('website');
    const sideBySide = fullHeight && root.classList.contains('without-details');
    vertical.style.left = `${log * 100}%`;
    vertical.style.height = sideBySide ? '100%' : `${top * 100}%`;
    horizontal.style.top = `${top * 100}%`;
    horizontal.hidden = sideBySide;
  }

  function splitter(orientation, key, minBefore, minAfter) {
    const handle = document.createElement('div');
    handle.className = `splitter splitter-${orientation}`;
    handle.addEventListener('pointerdown', (event) => {
      if (event.button !== 0) return;
      event.preventDefault();
      handle.setPointerCapture(event.pointerId);
      root.classList.add('resizing');
    });
    handle.addEventListener('pointermove', (event) => {
      if (!handle.hasPointerCapture(event.pointerId)) return;
      const rect = root.getBoundingClientRect();
      const [offset, size] = orientation === 'vertical' ? [event.clientX - rect.left, rect.width] : [event.clientY - rect.top, rect.height];
      splits = { ...splits, [key]: clamp(offset / size, size, minBefore, minAfter) };
      layout();
    });
    const finish = (event) => {
      if (!handle.hasPointerCapture(event.pointerId)) return;
      handle.releasePointerCapture(event.pointerId);
      root.classList.remove('resizing');
      onChange({ ...splits });
    };
    handle.addEventListener('pointerup', finish);
    handle.addEventListener('pointercancel', finish);
    return handle;
  }

  new ResizeObserver(layout).observe(root);
  layout();

  return {
    /** Applies stored splits; values that aren't fractions between 0 and 1 keep their defaults. */
    set(stored) {
      const valid = (value) => typeof value === 'number' && value > 0 && value < 1;
      splits = {
        log: valid(stored?.log) ? stored.log : DEFAULT_SPLITS.log,
        top: valid(stored?.top) ? stored.top : DEFAULT_SPLITS.top,
      };
      layout();
    },
    /** Shows the details pane in the grid, or lays out the files pane in its place. */
    setDetails(shown) {
      root.classList.toggle('without-details', !shown);
      layout();
    },
    /** Lays out the files and diff panes for `lineDiff`, or the one scroll in their place for `whatChanged`. */
    setChanges(tool) {
      root.classList.toggle('what-changed', tool === 'whatChanged');
      layout();
    },
    /** Lays out the Website view in the place of the files and diff panes or the one scroll, or takes it away. */
    setWebsite(shown) {
      root.classList.toggle('website', shown);
      layout();
    },
  };
}

function clamp(fraction, size, minBefore, minAfter) {
  if (size <= 0) return fraction;
  // too small for both minimums: the space is shared in their proportion
  if (size < minBefore + minAfter) return minBefore / (minBefore + minAfter);
  return Math.min(Math.max(fraction, minBefore / size), 1 - minAfter / size);
}

/** Reports a preview page's address and scroll to Heres and applies the scrolls it sends; a classic script in the page's HeresPreview world. */
(() => {
  const handler = globalThis.webkit?.messageHandlers?.heresPreview;
  if (handler === undefined) return;
  const POLL_MS = 500;
  const QUIET_MS = 50;
  let reported = null;
  // the position of the last scroll applied for Heres and when, until the page scrolls elsewhere
  let applied = null;
  let scheduled = false;

  const address = () => location.pathname + location.search + location.hash;

  function postLocation() {
    reported = address();
    handler.postMessage({ kind: 'location', address: reported, title: document.title });
  }

  document.addEventListener('DOMContentLoaded', postLocation);
  addEventListener('hashchange', postLocation);
  addEventListener('popstate', postLocation);
  // a page restored from the back-forward cache fires no DOMContentLoaded
  addEventListener('pageshow', (event) => {
    if (event.persisted) postLocation();
  });
  setInterval(() => {
    if (reported !== null && address() !== reported) postLocation();
  }, POLL_MS);

  addEventListener(
    'scroll',
    () => {
      if (scheduled) return;
      scheduled = true;
      requestAnimationFrame(() => {
        scheduled = false;
        const x = scrollX;
        const y = scrollY;
        if (applied !== null && (performance.now() - applied.at < QUIET_MS || (x === applied.x && y === applied.y))) return;
        applied = null;
        handler.postMessage({ kind: 'scroll', x, y });
      });
    },
    { passive: true },
  );

  globalThis.heresPreview = {
    /** Scrolls to a position in CSS px without reporting it. */
    scrollTo(x, y) {
      applied = { x, y, at: performance.now() };
      window.scrollTo({ left: x, top: y, behavior: 'instant' });
      // the page clamps the position to its size
      Object.assign(applied, { x: scrollX, y: scrollY });
    },
  };
})();

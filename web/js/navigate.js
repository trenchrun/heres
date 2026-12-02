/** Decisions for showing a requested commit and for following HEAD as it moves. */

/** Decides the next move to show a commit: select it (clearing a filter that hides it), widen the scope to all branches, or report it missing. */
export function navigationStep(hash, { isLoaded, scope, isFilteredOut }) {
  if (isLoaded(hash)) return { kind: 'select', clearFilter: isFilteredOut(hash) };
  return scope === 'all' ? { kind: 'missing' } : { kind: 'widen' };
}

/** Returns the commit Follow HEAD selects after a load, or null. */
export function followTarget({ enabled, previousHead, head, isLoaded, rangeShown = false }) {
  // no previous HEAD means the window's first load, which keeps the log's own selection
  if (!enabled || rangeShown || previousHead === null || head === null || head === previousHead) return null;
  return isLoaded(head) ? head : null;
}

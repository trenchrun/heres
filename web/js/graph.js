/** Lays out the commit graph: a lane and colour per commit, and the line segments between consecutive rows. */

/** @typedef {{ lane: number, color: number }} Node */
/** @typedef {{ from: number, to: number, color: number }} Edge */

/** Assigns lanes to commits in topological order; lines to parents outside the list stay open as tails below the last row. */
export function layoutGraph(commits) {
  const awaited = [];
  const colors = [];
  const nodes = new Array(commits.length);
  const edges = new Array(commits.length);
  let tails = [];
  let nextColor = 0;

  for (let row = 0; row < commits.length; row++) {
    const { hash, parents } = commits[row];
    let lane = awaited.indexOf(hash);
    if (lane === -1) {
      lane = freeSlot(awaited);
      colors[lane] = nextColor++;
    }
    nodes[row] = { lane, color: colors[lane] };

    const ended = [];
    for (let slot = lane + 1; slot < awaited.length; slot++) {
      if (awaited[slot] === hash) ended.push(slot);
    }
    awaited[lane] = parents.length > 0 ? parents[0] : null;
    const merged = [];
    const opened = [];
    for (let index = 1; index < parents.length; index++) {
      let slot = awaited.indexOf(parents[index]);
      if (slot === -1) {
        slot = freeSlot(awaited);
        awaited[slot] = parents[index];
        colors[slot] = nextColor++;
        opened.push(slot);
      }
      merged.push(slot);
    }
    // the lines ending here are freed only now, so this commit's own parents don't take their slots
    for (const slot of ended) awaited[slot] = null;

    const next = row + 1 < commits.length ? commits[row + 1].hash : null;
    const nextLane = next === null ? -1 : awaited.indexOf(next);
    const rowEdges = [];
    for (let slot = 0; slot < awaited.length; slot++) {
      if (awaited[slot] === null || opened.includes(slot)) continue;
      rowEdges.push({ from: slot, to: awaited[slot] === next ? nextLane : slot, color: colors[slot] });
    }
    for (const slot of merged) rowEdges.push({ from: lane, to: slot, color: colors[slot] });
    if (next === null) {
      edges[row] = [];
      tails = rowEdges;
    } else {
      edges[row] = rowEdges;
    }
  }
  return { nodes, edges, tails, width: awaited.length };
}

function freeSlot(awaited) {
  const slot = awaited.indexOf(null);
  return slot === -1 ? awaited.length : slot;
}

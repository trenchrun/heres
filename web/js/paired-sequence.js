/** Pairs two sequences of keyed items by order: equal keys kept by their shortest edit script, alike items paired between them. */

import { editScript } from './word-diff.js';

/** Each shown item as [old index, new index], null on the side it lacks: equal keys kept by their shortest edit script, items `alike` paired between. */
export function pairedSequence(oldKeys, newKeys, alike) {
  const script = editScript(oldKeys, newKeys);
  const result = [];
  let [oldIndex, newIndex, removed, added] = [0, 0, [], []];
  const gap = () => {
    result.push(...paired(removed, added, alike));
    [removed, added] = [[], []];
  };
  while (oldIndex < oldKeys.length || newIndex < newKeys.length) {
    if (oldIndex < oldKeys.length && script.removed[oldIndex]) {
      removed.push(oldIndex++);
    } else if (newIndex < newKeys.length && script.added[newIndex]) {
      added.push(newIndex++);
    } else {
      gap();
      result.push([oldIndex++, newIndex++]);
    }
  }
  gap();
  return result;
}

// a stretch's pairs in order, each removed item with the first alike added item after the last pair, then its other removed and added items;
// after as many failed comparisons as the stretch has items, the rest stay unpaired
function paired(removed, added, alike) {
  const pairs = [];
  const pairedNew = new Set();
  const pairedOld = new Set();
  let [next, failures] = [0, 0];
  const budget = removed.length + added.length;
  for (const oldIndex of removed) {
    for (let at = next; at < added.length && failures < budget; at++) {
      if (alike(oldIndex, added[at])) {
        pairs.push([oldIndex, added[at]]);
        pairedOld.add(oldIndex);
        pairedNew.add(added[at]);
        next = at + 1;
        break;
      }
      failures++;
    }
  }
  return [
    ...pairs,
    ...removed.filter((index) => !pairedOld.has(index)).map((index) => [index, null]),
    ...added.filter((index) => !pairedNew.has(index)).map((index) => [null, index]),
  ];
}

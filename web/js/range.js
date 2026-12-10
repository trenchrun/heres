/** Decisions for a range of commits: the toolbar toggle naming its ends, and the details summary of its combined changes. */

import { shortHash } from './format.js';
import { fill } from './words.js';

// the log's label order after the checked-out branch
const REF_KINDS = ['branch', 'remote', 'tag'];

/** The range toggle's label (its ends), badge (the commit count) and tooltip (full hashes); a null head is the working tree. */
export function rangeToggle({ base, head, refs, count, truncated }, words) {
  const name = (hash) => refNames(refs, hash)[0] ?? shortHash(hash);
  let badge = '';
  if (count !== null) badge = truncated ? `${number(count)}+` : number(count);
  return {
    label: head === null ? fill(words.range.toggleWorkingTree, { base: name(base) }) : `${name(base)} → ${name(head)}`,
    badge,
    title: ends(base, head, words),
  };
}

/** The details pane's lines for a range's combined changes: where it runs from and to, and its counts. */
export function rangeSummary({ base, head, refs, count, truncated, changes }, words) {
  const end = (hash) => {
    const names = refNames(refs, hash);
    return names.length === 0 ? shortHash(hash) : `${shortHash(hash)} (${names.join(', ')})`;
  };
  const parts = [];
  if (count !== null) parts.push(fill(truncated ? words.range.moreCommits : words.range.commits, { count, number: number(count) }));
  if (changes?.length === 0) parts.push('No changes');
  else if (changes) {
    const untracked = changes.filter((change) => change.untracked).length;
    const conflicted = changes.filter((change) => change.conflicted).length;
    parts.push(counted(changes.length, 'changed file', 'changed files'));
    if (untracked > 0) parts.push(fill(words.uncommitted.untracked, { count: number(untracked) }));
    if (conflicted > 0) parts.push(`${number(conflicted)} conflicted`);
  }
  return { ends: ends(end(base), head === null ? null : end(head), words), counts: parts.join(' · ') };
}

function ends(base, head, words) {
  return head === null ? fill(words.range.endsWorkingTree, { base }) : `From ${base} to ${head}`;
}

function refNames(refs, hash) {
  const at = refs.filter((ref) => ref.hash === hash);
  const ordered = [...at.filter((ref) => ref.current), ...REF_KINDS.flatMap((kind) => at.filter((ref) => ref.kind === kind && !ref.current))];
  return ordered.map((ref) => ref.short);
}

function counted(count, singular, plural) {
  return `${number(count)} ${count === 1 ? singular : plural}`;
}

function number(count) {
  return count.toLocaleString('en-US');
}

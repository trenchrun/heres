/** Decisions for a range of commits: the toolbar toggle naming its ends, and the details summary of its combined changes. */

import { shortHash } from './format.js';

// the log's label order after the checked-out branch
const REF_KINDS = ['branch', 'remote', 'tag'];

/** The range toggle's label (its ends), badge (the commit count) and tooltip (full hashes); a null head is the working tree. */
export function rangeToggle({ base, head, refs, count, truncated }) {
  const name = (hash) => refNames(refs, hash)[0] ?? shortHash(hash);
  let badge = '';
  if (count !== null) badge = truncated ? `${number(count)}+` : number(count);
  return {
    label: `${name(base)} → ${head === null ? 'working tree' : name(head)}`,
    badge,
    title: `From ${base} to ${head ?? 'the working tree'}`,
  };
}

/** The details pane's lines for a range's combined changes: where it runs from and to, and its counts. */
export function rangeSummary({ base, head, refs, count, truncated, changes }) {
  const end = (hash) => {
    const names = refNames(refs, hash);
    return names.length === 0 ? shortHash(hash) : `${shortHash(hash)} (${names.join(', ')})`;
  };
  const parts = [];
  if (count !== null) parts.push(truncated ? `More than ${number(count)} commits` : counted(count, 'commit', 'commits'));
  if (changes?.length === 0) parts.push('No changes');
  else if (changes) {
    const untracked = changes.filter((change) => change.untracked).length;
    const conflicted = changes.filter((change) => change.conflicted).length;
    parts.push(counted(changes.length, 'changed file', 'changed files'));
    if (untracked > 0) parts.push(`${number(untracked)} untracked`);
    if (conflicted > 0) parts.push(`${number(conflicted)} conflicted`);
  }
  return { ends: `From ${end(base)} to ${head === null ? 'the working tree' : end(head)}`, counts: parts.join(' · ') };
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

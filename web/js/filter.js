/** Commit search and the branch scopes the log can show. */

const HASH_PREFIX = /^[0-9a-f]{4,}$/;
const SCOPE_GROUPS = [
  ['branch', 'Local'],
  ['remote', 'Remote'],
];

/** Returns the indices of the commits whose subject, names or emails contain the query, ignoring case, or whose hash it prefixes; `agents` keeps agent ones. */
export function filterCommits(commits, query, agents = null) {
  const needle = query.trim().toLowerCase();
  if (needle === '' && agents === null) return commits.map((_, index) => index);
  const hashPrefix = HASH_PREFIX.test(needle);
  const indices = [];
  commits.forEach((commit, index) => {
    if (agents !== null && agents[index].length === 0) return;
    if (needle === '' || matches(commit, needle, hashPrefix)) indices.push(index);
  });
  return indices;
}

function matches(commit, needle, hashPrefix) {
  return (
    commit.subject.toLowerCase().includes(needle) ||
    commit.author.toLowerCase().includes(needle) ||
    commit.email.toLowerCase().includes(needle) ||
    commit.coauthors.some(({ name, email }) => name.toLowerCase().includes(needle) || email.toLowerCase().includes(needle)) ||
    (hashPrefix && commit.hash.startsWith(needle))
  );
}

/** Lists the log scopes in display order: all branches, HEAD, then the local and remote branches, each sorted by name. */
export function scopeOptions(refs) {
  const options = [
    { value: 'all', label: 'All branches', group: null },
    { value: 'head', label: 'HEAD', group: null },
  ];
  for (const [kind, group] of SCOPE_GROUPS) {
    const names = refs.filter((ref) => ref.kind === kind).sort((a, b) => byName(a.short, b.short));
    options.push(...names.map((ref) => ({ value: ref.name, label: ref.short, group })));
  }
  return options;
}

function byName(a, b) {
  const [lowerA, lowerB] = [a.toLowerCase(), b.toLowerCase()];
  if (lowerA !== lowerB) return lowerA < lowerB ? -1 : 1;
  return a < b ? -1 : a > b ? 1 : 0;
}

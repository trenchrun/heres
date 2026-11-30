/** The changed-files tree: a commit's changes nested under the directories of their paths. */

/** @typedef {import('./parse.js').Change} Change */
/** @typedef {{ type: 'dir', name: string, path: string, children: TreeNode[], fileCount: number }
            | { type: 'file', name: string, change: Change }} TreeNode */

/** Nests changes under the directories of their new paths, merging single-directory chains and sorting directories first. */
export function buildTree(changes) {
  const root = folder();
  for (const change of changes) {
    const segments = change.path.split('/');
    const name = segments.pop();
    let parent = root;
    for (const segment of segments) {
      if (!parent.dirs.has(segment)) parent.dirs.set(segment, folder());
      parent = parent.dirs.get(segment);
    }
    parent.files.push({ type: 'file', name, change });
  }
  return nodes(root, '');
}

/** Returns the change whose new path, else whose old path, is the given path, or null. */
export function findChange(changes, path) {
  return changes.find((change) => change.path === path) ?? changes.find((change) => change.oldPath === path) ?? null;
}

function folder() {
  return { dirs: new Map(), files: [] };
}

function nodes(entry, prefix) {
  const dirs = [...entry.dirs].sort(([a], [b]) => byName(a, b)).map(([name, child]) => dirNode(name, child, prefix));
  const files = [...entry.files].sort((a, b) => byName(a.name, b.name));
  return [...dirs, ...files];
}

function dirNode(name, entry, prefix) {
  let path = prefix + name;
  // a directory holding only one directory takes it in, so a chain like src/app shows as one row
  while (entry.files.length === 0 && entry.dirs.size === 1) {
    const [[childName, child]] = entry.dirs;
    name += `/${childName}`;
    path += `/${childName}`;
    entry = child;
  }
  const children = nodes(entry, `${path}/`);
  const fileCount = children.reduce((total, child) => total + (child.type === 'dir' ? child.fileCount : 1), 0);
  return { type: 'dir', name, path, children, fileCount };
}

function byName(a, b) {
  const [lowerA, lowerB] = [a.toLowerCase(), b.toLowerCase()];
  if (lowerA !== lowerB) return lowerA < lowerB ? -1 : 1;
  return a < b ? -1 : a > b ? 1 : 0;
}

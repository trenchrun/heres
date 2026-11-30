import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildTree, findChange } from '../js/file-tree.js';

function change(path, oldPath = null) {
  return { status: oldPath ? 'R' : 'M', path, oldPath, similarity: oldPath ? 90 : null, added: 1, deleted: 0 };
}

function outline(nodes, depth = 0) {
  return nodes.flatMap((node) =>
    node.type === 'dir'
      ? [`${'  '.repeat(depth)}${node.name}/ (${node.fileCount})`, ...outline(node.children, depth + 1)]
      : [`${'  '.repeat(depth)}${node.name}`],
  );
}

test('buildTree nests files under their directories', () => {
  const tree = buildTree([change('src/main.txt'), change('docs/guide/intro.md'), change('docs/index.md'), change('README.md')]);
  assert.deepEqual(outline(tree), ['docs/ (2)', '  guide/ (1)', '    intro.md', '  index.md', 'src/ (1)', '  main.txt', 'README.md']);
});

test('buildTree gives a file node its change and its last path segment as name', () => {
  const main = change('src/main.txt');
  assert.deepEqual(buildTree([main])[0].children[0], { type: 'file', name: 'main.txt', change: main });
});

test('buildTree merges a directory holding only one directory with it', () => {
  const tree = buildTree([change('src/app/main.txt'), change('src/app/copy.txt')]);
  assert.deepEqual(outline(tree), ['src/app/ (2)', '  copy.txt', '  main.txt']);
});

test('buildTree merges a chain of single-directory directories into one node with the full path', () => {
  const [node] = buildTree([change('a/b/c/file.txt')]);
  assert.deepEqual({ name: node.name, path: node.path }, { name: 'a/b/c', path: 'a/b/c' });
});

test('buildTree gives a merged nested directory its path from the root', () => {
  const tree = buildTree([change('src/app/ui/view.js'), change('src/main.txt')]);
  assert.deepEqual(outline(tree), ['src/ (2)', '  app/ui/ (1)', '    view.js', '  main.txt']);
  assert.equal(tree[0].children[0].path, 'src/app/ui');
});

test('buildTree does not merge a directory that holds files besides its one directory', () => {
  const tree = buildTree([change('src/app/main.txt'), change('src/util.txt')]);
  assert.deepEqual(outline(tree), ['src/ (2)', '  app/ (1)', '    main.txt', '  util.txt']);
});

test('buildTree puts directories before files at each level', () => {
  const tree = buildTree([change('a.txt'), change('z/file.txt')]);
  assert.deepEqual(outline(tree), ['z/ (1)', '  file.txt', 'a.txt']);
});

test('buildTree sorts names ignoring case, then by exact name', () => {
  const tree = buildTree([change('b.txt'), change('B.txt'), change('a.txt'), change('C.txt'), change('Lib/x'), change('docs/y')]);
  assert.deepEqual(outline(tree), ['docs/ (1)', '  y', 'Lib/ (1)', '  x', 'a.txt', 'B.txt', 'b.txt', 'C.txt']);
});

test('buildTree counts the files below a directory, nested ones included', () => {
  const tree = buildTree([change('src/a.txt'), change('src/app/b.txt'), change('src/app/ui/c.txt'), change('src/lib/d.txt')]);
  assert.deepEqual(
    tree.map((node) => [node.path, node.fileCount]),
    [['src', 4]],
  );
  assert.deepEqual(
    tree[0].children.filter((node) => node.type === 'dir').map((node) => [node.path, node.fileCount]),
    [['src/app', 2], ['src/lib', 1]],
  );
});

test('buildTree places a rename under its new path\'s directory', () => {
  const rename = change('src/helpers.txt', 'lib/util.txt');
  const tree = buildTree([rename, change('src/main.txt')]);
  assert.deepEqual(outline(tree), ['src/ (2)', '  helpers.txt', '  main.txt']);
});

test('buildTree returns no nodes for no changes', () => {
  assert.deepEqual(buildTree([]), []);
});

test('findChange matches a change by its new path', () => {
  const main = change('src/main.txt');
  assert.equal(findChange([change('README.md'), main], 'src/main.txt'), main);
});

test('findChange matches a rename by its old path', () => {
  const rename = change('src/helpers.txt', 'src/util.txt');
  assert.equal(findChange([change('README.md'), rename], 'src/util.txt'), rename);
});

test('findChange prefers a change\'s new path to another change\'s old path', () => {
  const copy = change('src/app/copy.txt', 'src/app/main.txt');
  const main = change('src/app/main.txt');
  assert.equal(findChange([copy, main], 'src/app/main.txt'), main);
});

test('findChange returns null when no change has the path', () => {
  assert.equal(findChange([change('src/helpers.txt', 'src/util.txt')], 'src/other.txt'), null);
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { settingsDiff } from '../js/settings-diff.js';

const MIB = 1024 * 1024;
const OWNERS = ['claims', 'pricing', 'support', 'marketing'];

// a section of ten settings, as context lines; every tenth section's limit changes, so one setting in 100
function section(index, json) {
  const settings = [
    ['title', `"Section ${index} of the site settings, shown on the plans page beside the prices of each plan and in the help centre's pages for owners"`],
    ['enabled', index % 2 === 0 ? 'true' : 'false'],
    ['limit', String(index)],
    ['rate', String((index % 97) / 10 + 0.25)],
    ['colour', `"#${((index * 2654435761) % 0xffffff).toString(16).padStart(6, '0')}"`],
    ['owner', `"${OWNERS[index % 4]}"`],
    ['note', `"Reviewed with the ${OWNERS[(index + 1) % 4]} team each quarter, and whenever a plan's price, cover or waiting period changes at all"`],
    ['retries', String(index % 5)],
  ];
  const line = (key, value) => (json ? `    "${key}": ${value},` : `    ${key}: ${value}`);
  const lines = json ? [`   "section${index}": {`] : [` # settings of section ${index}`, ` section${index}:`];
  for (const [key, value] of settings) {
    if (key === 'limit' && index % 10 === 5) lines.push(`-${line(key, value)}`, `+${line(key, String(index + 1))}`);
    else lines.push(` ${line(key, value)}`);
  }
  if (json) lines.push('     "tags": ["cover", "claims"]', '   },');
  else lines.push('     tags:', '       - cover', '       - claims');
  return lines;
}

function generated(path, json) {
  const lines = json ? [' {'] : [' # generated settings'];
  let index = 0;
  for (let size = 0; size < MIB; index++) {
    const added = section(index, json);
    lines.push(...added);
    size += added.reduce((total, line) => total + line.length, 0);
  }
  if (json) lines.push('   "last": true', ' }');
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const text = [`diff --git a/${path} b/${path}`, `--- a/${path}`, `+++ b/${path}`, `@@ -1,${oldCount} +1,${newCount} @@`, ...lines, ''].join('\n');
  return { file: parsePatch(text)[0], sections: index };
}

for (const [path, json] of [['settings.json', true], ['settings.yaml', false]]) {
  const { file, sections } = generated(path, json);

  test(`settingsDiff lists a 1 MiB ${json ? 'JSON' : 'YAML'} file's changes in under 300 ms`, () => {
    // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
    settingsDiff(file, path);
    let fastest = Infinity;
    for (let run = 0; run < 3; run++) {
      const start = performance.now();
      settingsDiff(file, path);
      fastest = Math.min(fastest, performance.now() - start);
    }

    assert.ok(fastest < 300, `took ${fastest.toFixed(0)} ms`);
  });

  test(`the 1 MiB ${json ? 'JSON' : 'YAML'} file has about 20,000 settings, one in 100 changed`, () => {
    const result = settingsDiff(file, path);

    assert.ok(sections * 10 >= 18_000 && sections * 10 <= 25_000, `${sections * 10} settings`);
    assert.equal(result.counts.changed, Math.ceil((sections - 5) / 10));
  });
}

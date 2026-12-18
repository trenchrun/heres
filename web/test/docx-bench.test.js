import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MAX_TEXT, readDocx, wordDiff } from '../js/docx.js';
import { foldItems } from '../js/prose-diff.js';
import { zipArchive } from './helpers.js';

const W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PARAGRAPHS = 6000;
const CHANGED = 20;
const SENTENCE = 'The policy pays vet fees for an accident or illness, up to the limit on your schedule, after the excess you pay. ';

const p = (text, properties = '') => `<w:p>${properties === '' ? '' : `<w:pPr>${properties}</w:pPr>`}<w:r><w:t xml:space="preserve">${text}</w:t></w:r></w:p>`;

// paragraphs of about equal length up to MAX_TEXT: headings, list items and three-row tables among them; `changed` paragraphs have a word changed
function generated(changed) {
  const length = Math.floor((MAX_TEXT - 2000) / PARAGRAPHS);
  const text = (index) => {
    const words = `${index}: ${SENTENCE.repeat(2)}`.slice(0, length);
    return changed.has(index) ? words.replace('accident', 'injury') : words;
  };
  const blocks = [];
  for (let index = 0; index < PARAGRAPHS;) {
    if (index % 100 === 50) {
      const rows = [0, 1, 2].map((row) => `<w:tr>${[0, 1, 2].map((cell) => `<w:tc>${p(text(index + row * 3 + cell))}</w:tc>`).join('')}</w:tr>`);
      blocks.push(`<w:tbl>${rows.join('')}</w:tbl>`);
      index += 9;
    } else if (index % 25 === 0) {
      blocks.push(p(text(index++), '<w:pStyle w:val="Heading2"/>'));
    } else if (index % 10 < 3) {
      blocks.push(p(text(index), `<w:numPr><w:ilvl w:val="${index % 2}"/><w:numId w:val="1"/></w:numPr>`));
      index++;
    } else {
      blocks.push(p(text(index++)));
    }
  }
  return zipArchive([
    { name: 'word/document.xml', data: `<w:document xmlns:w="${W}" xmlns:r="${R}"><w:body>${blocks.join('')}</w:body></w:document>` },
    {
      name: 'word/_rels/document.xml.rels',
      data: '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        + `<Relationship Id="rId1" Type="${R}/styles" Target="styles.xml"/>`
        + `<Relationship Id="rId2" Type="${R}/numbering" Target="numbering.xml"/></Relationships>`,
    },
    {
      name: 'word/styles.xml',
      data: `<w:styles xmlns:w="${W}"><w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:pPr><w:outlineLvl w:val="1"/></w:pPr>`
        + '</w:style></w:styles>',
    },
    {
      name: 'word/numbering.xml',
      data: `<w:numbering xmlns:w="${W}"><w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/></w:lvl>`
        + '<w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/></w:lvl></w:abstractNum><w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
        + '</w:numbering>',
    },
  ]);
}

const changed = new Set(Array.from({ length: CHANGED }, (_, index) => index * 300 + 7));
const oldBytes = generated(new Set());
const newBytes = generated(changed);

async function merged() {
  return foldItems(wordDiff(await readDocx(oldBytes), await readDocx(newBytes)).prose.items);
}

test('readDocx of both sides, wordDiff and foldItems merge a Word document with 1 MiB of text in under 1,000 ms', async () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  await merged();
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    await merged();
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 1000, `took ${fastest.toFixed(0)} ms`);
});

test('the generated document has 1 MiB of text in 6,000 paragraphs, with 20 changed among them between folds', async () => {
  const document = await readDocx(newBytes);
  const text = document.leaves.reduce((sum, leaf) => sum + (leaf.cells ?? [leaf.runs]).flat().reduce((total, run) => total + run.text.length, 0), 0);
  const items = await merged();

  assert.ok(text > MAX_TEXT - 10_000 && text <= MAX_TEXT, `${text} characters`);
  assert.equal(document.leaves.at(-1).paragraph, PARAGRAPHS);
  assert.ok(document.leaves.some((leaf) => leaf.type === 'row'));
  assert.ok(document.leaves.some((leaf) => leaf.containers.some((container) => container.type === 'list')));
  assert.equal(items.filter((item) => item.kind === 'changed').length, CHANGED);
  assert.ok(items.filter((item) => item.kind === 'fold').length >= CHANGED - 1);
});

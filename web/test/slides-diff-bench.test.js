import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readPptx } from '../js/pptx.js';
import { foldSlides, slidesDiff } from '../js/slides-diff.js';
import { zipArchive } from './helpers.js';

const R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/relationships';
const NAMESPACES = `xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="${R}"`
  + ' xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
const SLIDES = 500;
const CHANGED = 10;
const BULLET = 'Claims for accidents and illness are paid within five working days of a complete claim';

const p = (text, level = 0) => `<a:p>${level === 0 ? '' : `<a:pPr lvl="${level}"/>`}<a:r><a:rPr lang="en-GB"/><a:t>${text}</a:t></a:r></a:p>`;
const shape = (placeholder, paragraphs) => `<p:sp><p:nvSpPr><p:cNvPr id="2" name="Shape"/><p:cNvSpPr/><p:nvPr>${placeholder}</p:nvPr></p:nvSpPr><p:spPr/>`
  + `<p:txBody><a:bodyPr/>${paragraphs.join('')}</p:txBody></p:sp>`;
const tree = (shapes) => `<p:cSld><p:spTree><p:nvGrpSpPr/><p:grpSpPr/>${shapes}</p:spTree></p:cSld>`;
const rels = (entries) => `<Relationships xmlns="${PACKAGE}">${entries.join('')}</Relationships>`;
const relationship = (id, type, target) => `<Relationship Id="${id}" Type="${R}/${type}" Target="${target}"/>`;

function generated(changed) {
  const entries = [];
  const listed = [];
  for (let index = 0; index < SLIDES; index++) {
    const number = index + 1;
    const bullets = [0, 1, 2, 3, 4].map((bullet) => {
      const text = `${number}.${bullet} ${BULLET}`;
      return p(changed.has(index) && bullet === 2 ? text.replace('five', 'three') : text, bullet % 2);
    });
    let shapes = shape('<p:ph type="title"/>', [p(`Slide ${number}: what the plan covers`)]) + shape('<p:ph idx="1"/>', bullets);
    if (index % 10 === 0) {
      const rows = [0, 1, 2].map((row) => `<a:tr>${[0, 1, 2].map((cell) => `<a:tc><a:txBody><a:bodyPr/>${p(`£${number * 10 + row * 3 + cell}`)}`
        + '</a:txBody></a:tc>').join('')}</a:tr>`);
      shapes += '<p:graphicFrame><p:nvGraphicFramePr/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">'
        + `<a:tbl><a:tblPr firstRow="1"/>${rows.join('')}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>`;
    }
    listed.push(`<p:sldId id="${255 + number}" r:id="rId${number}"/>`);
    entries.push(
      { name: `ppt/slides/slide${number}.xml`, data: `<p:sld ${NAMESPACES}>${tree(shapes)}</p:sld>` },
      { name: `ppt/slides/_rels/slide${number}.xml.rels`, data: rels([relationship('rIdNotes', 'notesSlide', `../notesSlides/notesSlide${number}.xml`)]) },
      { name: `ppt/notesSlides/notesSlide${number}.xml`, data: `<p:notes ${NAMESPACES}>${tree(shape('<p:ph type="body" idx="1"/>', [
        p(`Talk through slide ${number}: ask about pets and their ages.`)]))}</p:notes>` },
    );
  }
  const presentationRels = listed.map((_, index) => relationship(`rId${index + 1}`, 'slide', `slides/slide${index + 1}.xml`));
  return zipArchive([
    { name: 'ppt/presentation.xml', data: `<p:presentation ${NAMESPACES}><p:sldIdLst>${listed.join('')}</p:sldIdLst></p:presentation>` },
    { name: 'ppt/_rels/presentation.xml.rels', data: rels(presentationRels) },
    ...entries,
  ]);
}

const changed = new Set(Array.from({ length: CHANGED }, (_, index) => index * 50 + 3));
const oldBytes = generated(new Set());
const newBytes = generated(changed);

async function merged() {
  return foldSlides(slidesDiff(await readPptx(oldBytes), await readPptx(newBytes)).items);
}

test('readPptx of both sides, slidesDiff and foldSlides merge a deck of 500 slides in under 1,000 ms', async () => {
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

test('the generated deck has 500 slides with titles, bullets, tables and notes, and 10 changed among them between folds', async () => {
  const { slides } = await readPptx(newBytes);
  const items = await merged();

  assert.equal(slides.length, SLIDES);
  assert.deepEqual(slides[0].content.map((leaf) => leaf.type), ['heading', ...Array(5).fill('paragraph'), 'row', 'row', 'row']);
  assert.ok(slides.every((slide) => slide.notes.length === 1));
  assert.equal(items.filter((item) => item.kind === 'changed').length, CHANGED);
  assert.equal(items.filter((item) => item.kind === 'fold').length, CHANGED);
});

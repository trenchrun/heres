import { test } from 'node:test';
import assert from 'node:assert/strict';
import { crc32 } from 'node:zlib';
import { OfficeError } from '../js/ooxml.js';
import { MAX_TEXT, readPptx } from '../js/pptx.js';
import { loadFixtures, recordedContent, zipArchive } from './helpers.js';

const office = loadFixtures('office');

const R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/relationships';
const DRAWING = 'http://schemas.openxmlformats.org/drawingml/2006';
const NAMESPACES = `xmlns:a="${DRAWING}/main" xmlns:r="${R}" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"`
  + ' xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"';
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4]);

const relationship = (id, type, target, external = false) => `<Relationship Id="${id}" Type="${R}/${type}" Target="${target}"`
  + `${external ? ' TargetMode="External"' : ''}/>`;
const rels = (entries) => `<Relationships xmlns="${PACKAGE}">${entries.join('')}</Relationships>`;
const tree = (shapes) => `<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>${shapes}`
  + '</p:spTree></p:cSld>';

function pptxBytes(slides, { main = 'ppt/presentation.xml', packageRels = true, order = null, media = [] } = {}) {
  const folder = main.slice(0, main.lastIndexOf('/') + 1);
  const entries = [];
  const listed = [];
  slides.forEach((slide, index) => {
    const part = slide.part ?? `slides/slide${index + 1}.xml`;
    listed.push(`<p:sldId id="${slide.id ?? 256 + index}" r:id="rIdSlide${index}"/>`);
    const related = [...(slide.links ?? [])];
    if (slide.notes !== undefined) {
      related.push(relationship('rIdNotes', 'notesSlide', `../notesSlides/notesSlide${index + 1}.xml`));
      entries.push({ name: `${folder}notesSlides/notesSlide${index + 1}.xml`, data: `<p:notes ${NAMESPACES}>${tree(slide.notes)}</p:notes>` });
    }
    const show = slide.show === undefined ? '' : ` show="${slide.show}"`;
    entries.push({ name: `${folder}${part}`, data: `<p:sld ${NAMESPACES}${show}>${tree(slide.shapes)}</p:sld>` });
    const slash = part.lastIndexOf('/');
    if (related.length > 0) entries.push({ name: `${folder}${part.slice(0, slash)}/_rels/${part.slice(slash + 1)}.rels`, data: rels(related) });
  });
  const ids = (order ?? slides.map((_, index) => index)).map((index) => listed[index]);
  const presentationRels = slides.map((slide, index) => relationship(`rIdSlide${index}`, 'slide', slide.part ?? `slides/slide${index + 1}.xml`));
  entries.unshift(
    { name: main, data: `<p:presentation ${NAMESPACES}><p:sldIdLst>${ids.join('')}</p:sldIdLst></p:presentation>` },
    { name: `${folder}_rels/${main.slice(folder.length)}.rels`, data: rels(presentationRels) },
  );
  if (packageRels) entries.push({ name: '_rels/.rels', data: rels([relationship('rId1', 'officeDocument', main)]) });
  return zipArchive([...entries, ...media]);
}

const r = (text, properties = '') => `<a:r><a:rPr lang="en-GB"${properties}/><a:t>${text}</a:t></a:r>`;
const p = (content, properties = '') => `<a:p>${properties === '' ? '' : `<a:pPr${properties}`}${content}</a:p>`;
const pPr = (attributes, content = '') => (content === '' ? `${attributes}/>` : `${attributes}>${content}</a:pPr>`);
const body = (paragraphs) => `<p:txBody><a:bodyPr/><a:lstStyle/>${paragraphs.join('')}</p:txBody>`;
const shape = (paragraphs, placeholder = '') => `<p:sp><p:nvSpPr><p:cNvPr id="2" name="Shape"/><p:cNvSpPr/><p:nvPr>${placeholder}</p:nvPr></p:nvSpPr>`
  + `<p:spPr/>${body(paragraphs)}</p:sp>`;
const box = (...paragraphs) => shape(paragraphs);
const placeholder = (type, ...paragraphs) => shape(paragraphs, type === null ? '<p:ph idx="1"/>' : `<p:ph type="${type}"/>`);
const frame = (uri, content) => `<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="4" name="Frame"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>`
  + `<p:xfrm/><a:graphic><a:graphicData uri="${uri}">${content}</a:graphicData></a:graphic></p:graphicFrame>`;
const pic = (id, { description = null, media = '' } = {}) => `<p:pic><p:nvPicPr><p:cNvPr id="5" name="Picture"`
  + `${description === null ? '' : ` descr="${description}"`}/>`
  + `<p:cNvPicPr/><p:nvPr>${media}</p:nvPr></p:nvPicPr><p:blipFill><a:blip r:embed="${id}"/></p:blipFill><p:spPr/></p:pic>`;
const table = (rows, firstRow) => frame(`${DRAWING}/table`, `<a:tbl><a:tblPr${firstRow ? ' firstRow="1"' : ''}/><a:tblGrid/>${rows.map((cells) => `<a:tr>${
  cells.map((cell) => `<a:tc><a:txBody><a:bodyPr/>${cell.map((text) => p(r(text))).join('')}</a:txBody></a:tc>`).join('')}</a:tr>`).join('')}</a:tbl>`);
const notesBody = (...paragraphs) => placeholder('sldImg') + shape(paragraphs, '<p:ph type="body" idx="1"/>');

const runText = (runs) => runs.map((run) => run.text).join('');
const texts = (leaves) => leaves.map((leaf) => (leaf.runs === undefined ? leaf.cells.map(runText) : runText(leaf.runs)));
const deckOf = (slides, options) => readPptx(pptxBytes(slides, options));
const contentOf = async (shapes, options) => (await deckOf([{ shapes }], options)).slides[0].content;
const lists = (leaves) => leaves.map((leaf) => leaf.containers.filter((container) => container.type === 'list')
  .map(({ ordered }) => (ordered ? '1' : 'bullet')).join(' > '));

function refuses(reason) {
  return (error) => {
    assert.ok(error instanceof OfficeError, `expected an OfficeError, got ${error}`);
    assert.equal(error.reason, reason, error.message);
    return true;
  };
}

test('the presentation part is the one _rels/.rels names, else ppt/presentation.xml', async () => {
  const named = await deckOf([{ shapes: box(p(r('Named.'))) }], { main: 'deck/main.xml' });
  const fallback = await deckOf([{ shapes: box(p(r('Fallback.'))) }], { packageRels: false });

  assert.deepEqual([texts(named.slides[0].content), texts(fallback.slides[0].content)], [['Named.'], ['Fallback.']]);
});

test('slides follow p:sldIdLst\'s order, not their parts\' names', async () => {
  const deck = await deckOf([{ shapes: box(p(r('First part'))) }, { shapes: box(p(r('Second part'))) }], { order: [1, 0] });

  assert.deepEqual(deck.slides.map((slide) => texts(slide.content)[0]), ['Second part', 'First part']);
});

test('groups and Alternate Content are read through, the fallback before the first choice', async () => {
  const group = `<p:grpSp><p:nvGrpSpPr/><p:grpSpPr/>${box(p(r('In a group')))}</p:grpSp>`;
  const alternate = `<mc:AlternateContent><mc:Choice Requires="p14">${box(p(r('Choice')))}</mc:Choice>`
    + `<mc:Fallback>${box(p(r('Fallback')))}</mc:Fallback></mc:AlternateContent>`;
  const choiceOnly = `<mc:AlternateContent><mc:Choice Requires="p14">${box(p(r('Only choice')))}</mc:Choice></mc:AlternateContent>`;

  assert.deepEqual(texts(await contentOf(group + alternate + choiceOnly)), ['In a group', 'Fallback', 'Only choice']);
});

test('the title placeholder\'s text comes first, as a heading of level 2, its paragraphs joined by line breaks', async () => {
  const leaves = await contentOf(box(p(r('Before'))) + placeholder('title', p(r('Plans')), p(r('for 2024'))) + box(p(r('After'))));
  const centered = await contentOf(placeholder('ctrTitle', p(r('Cover'))));

  assert.deepEqual(leaves.map((leaf) => [leaf.type, leaf.level, runText(leaf.runs)]), [
    ['heading', 2, 'Plans\nfor 2024'], ['paragraph', undefined, 'Before'], ['paragraph', undefined, 'After'],
  ]);
  assert.deepEqual(centered.map((leaf) => [leaf.type, leaf.level]), [['heading', 2]]);
});

test('text reads runs, line breaks and fields\' text', async () => {
  const field = '<a:fld id="{B6F15528}" type="slidenum"><a:rPr lang="en-GB"/><a:t>11</a:t></a:fld>';
  const leaves = await contentOf(box(p(`${r('Priya Nair')}<a:br><a:rPr lang="en-GB"/></a:br>${r('Slide ')}${field}`)));

  assert.deepEqual(leaves[0].runs, [{ text: 'Priya Nair' }, { text: '\n', break: true }, { text: 'Slide 11' }]);
});

test('formatting: bold, italic, underline unless none, and strikethrough unless noStrike', async () => {
  const runs = (await contentOf(box(p(r('bold', ' b="1"') + r('italic', ' i="1"') + r('under', ' u="sng"') + r('struck', ' strike="sngStrike"')
    + r(' plain', ' b="0" u="none" strike="noStrike"'))))).at(0).runs;

  assert.deepEqual(runs, [
    { text: 'bold', strong: true }, { text: 'italic', em: true }, { text: 'under', underline: true }, { text: 'struck', strike: true },
    { text: ' plain' },
  ]);
});

test('a link\'s address is its a:hlinkClick relationship\'s external target', async () => {
  const link = (text, id) => `<a:r><a:rPr lang="en-GB"><a:hlinkClick r:id="${id}"/></a:rPr><a:t>${text}</a:t></a:r>`;
  const links = [relationship('rIdLink', 'hyperlink', 'https://example.com/reviews', true)];

  const deck = await deckOf([{ shapes: box(p(r('Read ') + link('reviews', 'rIdLink'))), links }]);

  assert.deepEqual(deck.slides[0].content[0].runs, [{ text: 'Read ' }, { text: 'reviews', link: 'https://example.com/reviews' }]);
});

test('a paragraph with a:buChar or a:buAutoNum is a list item, bulleted or numbered', async () => {
  const leaves = await contentOf(box(p(r('Dot'), pPr('', '<a:buChar char="•"/>')), p(r('Number'), pPr('', '<a:buAutoNum type="arabicPeriod"/>')),
    p(r('Plain'))));

  assert.deepEqual(lists(leaves), ['bullet', '1', '']);
});

test('a paragraph in a body, object or untyped placeholder is a list item unless it has a:buNone', async () => {
  const leaves = await contentOf(placeholder(null, p(r('Untyped'))) + placeholder('body', p(r('Body'))) + placeholder('obj', p(r('Object')))
    + placeholder(null, p(r('No bullet'), pPr('', '<a:buNone/>'))) + placeholder('subTitle', p(r('Subtitle'))) + box(p(r('Text box'))));

  assert.deepEqual(lists(leaves), ['bullet', 'bullet', 'bullet', '', '', '']);
});

test('levels 0 to 8 nest each item in the item before it, out-of-range levels clamped', async () => {
  const item = (level) => p(r(`Level ${level}`), pPr(level === 0 ? '' : ` lvl="${level}"`));
  const leaves = await contentOf(placeholder(null, ...[0, 1, 2, 3, 4, 5, 6, 7, 8].map(item), p(r('Beyond'), pPr(' lvl="12"')), item(1)));

  assert.deepEqual(leaves.map((leaf) => leaf.containers.length / 2), [1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 2]);
  assert.equal(leaves[1].containers[0], leaves[0].containers[0]);
  assert.equal(leaves[10].containers[2], leaves[1].containers[2]);
  assert.notEqual(leaves[10].containers[3], leaves[1].containers[3]);
});

test('a table\'s rows are row leaves, its first a header when firstRow is set, each cell\'s paragraphs joined by line breaks', async () => {
  const withHeader = await contentOf(table([[['Plan'], ['Monthly']], [['Basic', 'accidents'], ['£9']]], true));
  const without = await contentOf(table([[['Plan']], [['Basic']]], false));

  assert.deepEqual(withHeader.map((leaf) => [leaf.type, leaf.header, leaf.cells]), [
    ['row', true, [[{ text: 'Plan' }], [{ text: 'Monthly' }]]],
    ['row', false, [[{ text: 'Basic' }, { text: '\n', break: true }, { text: 'accidents' }], [{ text: '£9' }]]],
  ]);
  assert.deepEqual(withHeader[0].containers, [{ type: 'table', align: [null, null] }]);
  assert.equal(withHeader[1].containers[0], withHeader[0].containers[0]);
  assert.deepEqual(without.map((leaf) => leaf.header), [false, false]);
});

test('a picture is an image run in its own paragraph, its description else its file name, with its part\'s CRC-32', async () => {
  const links = [relationship('rIdLogo', 'image', '../media/logo.png')];
  const media = [{ name: 'ppt/media/logo.png', data: PNG }];

  const deck = await deckOf([{ shapes: pic('rIdLogo', { description: 'Paws logo' }) + pic('rIdLogo'), links }], { media });

  assert.deepEqual(deck.slides[0].content.map((leaf) => [leaf.type, leaf.runs, leaf.containers]), [
    ['paragraph', [{ text: 'Paws logo', image: { src: 'ppt/media/logo.png', title: null, crc: crc32(PNG) } }], []],
    ['paragraph', [{ text: 'logo.png', image: { src: 'ppt/media/logo.png', title: null, crc: crc32(PNG) } }], []],
  ]);
});

test('charts, diagrams, embedded objects, other graphics, videos and sounds are placeholders in their own paragraphs', async () => {
  const links = [relationship('rIdPoster', 'image', '../media/poster.png')];
  const shapes = frame(`${DRAWING}/chart`, '<c:chart r:id="rId9"/>') + frame(`${DRAWING}/diagram`, '<dgm:relIds/>')
    + frame('http://schemas.openxmlformats.org/presentationml/2006/ole', '<p:oleObj progId="Excel.Sheet.12"/>') + frame('urn:other', '<x:thing/>')
    + pic('rIdPoster', { media: '<a:videoFile r:link="rIdVideo"/>' }) + pic('rIdPoster', { media: '<a:audioFile r:link="rIdSound"/>' });

  const deck = await deckOf([{ shapes, links }], { media: [{ name: 'ppt/media/poster.png', data: PNG }] });

  assert.deepEqual(deck.slides[0].content.map((leaf) => leaf.runs), ['chart', 'diagram', 'object', 'object', 'video', 'sound']
    .map((kind) => [{ text: '', placeholder: kind }]));
});

test('shapes and paragraphs without text are skipped', async () => {
  const leaves = await contentOf(box(p('')) + box(p(r('  '))) + '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Line"/></p:nvSpPr><p:spPr/></p:sp>'
    + '<p:cxnSp><p:nvCxnSpPr/></p:cxnSp>' + box(p(r('Kept'))));

  assert.deepEqual(texts(leaves), ['Kept']);
});

test('speaker notes are the notes slide\'s body placeholder\'s paragraphs, without lists', async () => {
  const notes = box(p(r('Not the body'))) + notesBody(p(r('Lead with speed.')), p(r('Then the price.')));

  const deck = await deckOf([{ shapes: box(p(r('Slide'))), notes }, { shapes: box(p(r('No notes'))) }]);

  assert.deepEqual(deck.slides[0].notes.map((leaf) => [leaf.type, runText(leaf.runs), leaf.containers]), [
    ['paragraph', 'Lead with speed.', []], ['paragraph', 'Then the price.', []],
  ]);
  assert.deepEqual(deck.slides[1].notes, []);
});

test('a slide with show="0" is hidden', async () => {
  const deck = await deckOf([{ shapes: box(p(r('Hidden'))), show: '0' }, { shapes: box(p(r('Shown'))), show: '1' }, { shapes: box(p(r('Plain'))) }]);

  assert.deepEqual(deck.slides.map((slide) => slide.hidden), [true, false, false]);
});

test('each slide has its position, its sldId id, and its content and notes each numbered from 1', async () => {
  const content = placeholder('title', p(r('Title'))) + box(p(''), p(r('Text'))) + table([[['A', 'B']], [['C']]], false) + pic('rIdLogo');
  const links = [relationship('rIdLogo', 'image', '../media/logo.png')];

  const deck = await deckOf([{ shapes: box(p(r('First'))), id: 300 }, { shapes: content, notes: notesBody(p(''), p(r('Note'))), links, id: 290 }], {
    media: [{ name: 'ppt/media/logo.png', data: PNG }],
  });
  const [first, second] = deck.slides;

  assert.deepEqual([first.position, first.id, second.position, second.id], [1, '300', 2, '290']);
  assert.deepEqual(second.content.map((leaf) => [leaf.lines, leaf.paragraph]), [[[1, 1], 1], [[2, 2], 3], [[3, 3], 4], [[4, 4], 6], [[5, 5], 7]]);
  assert.deepEqual(second.notes.map((leaf) => [leaf.lines, leaf.paragraph]), [[[1, 1], 2]]);
});

test('a file that isn\'t a zip, or a zip without the presentation part, isn\'t a deck', async () => {
  await assert.rejects(readPptx(new TextEncoder().encode('Not a deck')), refuses('notDeck'));
  await assert.rejects(readPptx(zipArchive([{ name: 'word/document.xml', data: '<document/>' }])), refuses('notDeck'));
});

test('a deck with more than MAX_TEXT characters of text in its slides and notes is refused, and one at it reads', async () => {
  const slides = (last) => [{ shapes: box(p(r('a'.repeat(MAX_TEXT - 10)))) }, { shapes: box(p(r('Slide'))), notes: notesBody(p(r(last))) }];

  const atLimit = await deckOf(slides('Notes'));

  assert.equal(atLimit.slides.length, 2);
  await assert.rejects(deckOf(slides('Notes!')), refuses('tooMuchText'));
});

const pitch = (subject) => readPptx(recordedContent(office, subject, 'sales/pitch.pptx'));
const outline = (slide) => slide.content.map((leaf) => {
  const text = leaf.runs === undefined ? leaf.cells.map(runText).join(' | ') : runText(leaf.runs);
  const special = leaf.runs?.find((run) => run.placeholder !== undefined || run.image !== undefined);
  const listed = leaf.containers.filter((container) => container.type === 'list');
  const marker = listed.length === 0 ? '' : `${'  '.repeat(listed.length - 1)}${listed.at(-1).ordered ? '1.' : '-'} `;
  const prefix = leaf.type === 'heading' ? '## ' : leaf.type === 'row' ? (leaf.header ? 'header: ' : 'row: ') : marker;
  if (special?.placeholder !== undefined) return `[${special.placeholder}]`;
  if (special?.image !== undefined) return `[picture: ${text}]`;
  return `${prefix}${text}`;
});

test('Start the office files: the pitch\'s 16 slides with their titles, lists, table, placeholders and link', async () => {
  const { slides } = await pitch('Start the office files');

  const expected = Array.from({ length: 16 }, (_, index) => [index + 1, `${256 + index}`, false]);

  assert.deepEqual(slides.map((slide) => [slide.position, slide.id, slide.hidden]), expected);
  assert.deepEqual(slides.slice(0, 9).map(outline), [
    ['## Paws & Claws', 'Pet insurance that pays in days', '[picture: Paws & Claws logo]'],
    ['## Why pet owners switch', '- Claims paid in five days', '- Cover for dogs, cats and rabbits', '  - Exotic pets on request',
      '- No excess on the first claim'],
    ['## Plans', 'header: Plan | Monthly | Vet fees', 'row: Basic | £9 | £2,000', 'row: Plus | £15 | £4,000', 'row: Premium | £24 | £8,000'],
    ['## How a claim works', '1. Snap the vet\'s invoice', '1. Send it in the app', '1. Get paid in days'],
    ['## Claims paid in 2024', '[chart]'],
    ['## Our claims process', '[diagram]'],
    ['## See it in action', '[video]'],
    ['## What customers say', '“Paid before we got home from the vet.” Sam, Leeds', 'Read more reviews at pawsandclaws.example/reviews'],
    ['## Our promise', 'Fast, fair and friendly, never cheap.'],
  ]);
  assert.deepEqual(slides[7].content[2].runs[1], { text: 'pawsandclaws.example/reviews', link: 'https://pawsandclaws.example/reviews' });
  assert.deepEqual(outline(slides[9]), ['## Who we cover', '- Dogs', '- Cats', '- Rabbits']);
  assert.deepEqual(outline(slides[10]), ['## The team', 'Priya Nair, founder\nLeeds office', 'Slide 11']);
});

test('Start the office files: the pitch\'s speaker notes', async () => {
  const { slides } = await pitch('Start the office files');

  assert.deepEqual(slides.map((slide) => texts(slide.notes)).map((notes, index) => [index + 1, notes]).filter(([, notes]) => notes.length > 0), [
    [2, ['Lead with the claims speed: it\'s what the survey ranked first.']],
    [3, ['Premium launched in March.']],
    [8, ['Ask Sam whether we can use the photo too.']],
    [14, ['Mention the Edinburgh pilot.']],
  ]);
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { crc32 } from 'node:zlib';
import { MAX_TEXT, readDocx, wordDiff } from '../js/docx.js';
import { OfficeError } from '../js/ooxml.js';
import { entryBytes, readZip } from '../js/zip.js';
import { loadFixtures, recordedContent, zipArchive } from './helpers.js';

const office = loadFixtures('office');

const W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const STRICT = 'http://purl.oclc.org/ooxml/wordprocessingml/main';
const R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/relationships';
const DRAWING = 'http://schemas.openxmlformats.org/drawingml/2006';
const NAMESPACES = `xmlns:w="${W}" xmlns:r="${R}" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"`
  + ` xmlns:wp="${DRAWING}/wordprocessingDrawing" xmlns:a="${DRAWING}/main" xmlns:pic="${DRAWING}/picture" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office"`
  + ' xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape"';
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4]);

const relationship = (id, type, target, external = false) => `<Relationship Id="${id}" Type="${R}/${type}" Target="${target}"`
  + `${external ? ' TargetMode="External"' : ''}/>`;
const rels = (entries) => `<Relationships xmlns="${PACKAGE}">${entries.join('')}</Relationships>`;

function docxBytes(body, { styles = null, numbering = null, links = [], media = [], main = 'word/document.xml', strict = false, packageRels = true } = {}) {
  const [w, namespaces, namespace] = strict ? ['x', `xmlns:x="${STRICT}" xmlns:r="${R}"`, STRICT] : ['w', NAMESPACES, W];
  const folder = main.slice(0, main.lastIndexOf('/') + 1);
  const related = [...links];
  if (styles !== null) related.push(relationship('rIdStyles', 'styles', 'styles.xml'));
  if (numbering !== null) related.push(relationship('rIdNumbering', 'numbering', 'numbering.xml'));
  const document = `<?xml version="1.0" encoding="UTF-8"?>\r\n<${w}:document ${namespaces}><${w}:body>${body}</${w}:body></${w}:document>`;
  const entries = [{ name: main, data: document }];
  if (packageRels) entries.push({ name: '_rels/.rels', data: rels([relationship('rId1', 'officeDocument', main)]) });
  if (related.length > 0) entries.push({ name: `${folder}_rels/${main.slice(folder.length)}.rels`, data: rels(related) });
  if (styles !== null) entries.push({ name: `${folder}styles.xml`, data: `<${w}:styles xmlns:${w}="${namespace}">${styles}</${w}:styles>` });
  if (numbering !== null) entries.push({ name: `${folder}numbering.xml`, data: `<w:numbering xmlns:w="${W}">${numbering}</w:numbering>` });
  return zipArchive([...entries, ...media]);
}

const p = (content, properties = '') => `<w:p>${properties === '' ? '' : `<w:pPr>${properties}</w:pPr>`}${content}</w:p>`;
const r = (text, properties = '') => `<w:r>${properties === '' ? '' : `<w:rPr>${properties}</w:rPr>`}<w:t xml:space="preserve">${text}</w:t></w:r>`;
const read = (body, options) => readDocx(docxBytes(body, options));
const leavesOf = async (body, options) => (await read(body, options)).leaves;
const runText = (runs) => runs.map((run) => run.text).join('');
const texts = (leaves) => leaves.map((leaf) => (leaf.runs === undefined ? leaf.cells.map(runText) : runText(leaf.runs)));
const runsOf = async (body, options) => (await leavesOf(body, options))[0].runs;

const style = (id, name, { basedOn = null, properties = '', type = 'paragraph', isDefault = false } = {}) => `<w:style w:type="${type}"`
  + `${isDefault ? ' w:default="1"' : ''} w:styleId="${id}"><w:name w:val="${name}"/>${basedOn === null ? '' : `<w:basedOn w:val="${basedOn}"/>`}`
  + `${properties === '' ? '' : `<w:pPr>${properties}</w:pPr>`}</w:style>`;
const level = (ilvl, format, start = 1) => `<w:lvl w:ilvl="${ilvl}"><w:start w:val="${start}"/><w:numFmt w:val="${format}"/><w:lvlText w:val="%1."/></w:lvl>`;
const abstract = (id, levels) => `<w:abstractNum w:abstractNumId="${id}">${levels.join('')}</w:abstractNum>`;
const num = (id, abstractId, overrides = '') => `<w:num w:numId="${id}"><w:abstractNumId w:val="${abstractId}"/>${overrides}</w:num>`;
const numbered = (numId, ilvl = 0) => `<w:numPr><w:ilvl w:val="${ilvl}"/><w:numId w:val="${numId}"/></w:numPr>`;
const lists = (leaves) => leaves.map((leaf) => leaf.containers.filter((container) => container.type === 'list')
  .map(({ ordered, start, style: listStyle }) => (ordered ? `${listStyle ?? '1'}${start}` : 'bullet')).join(' > '));

function refuses(reason) {
  return (error) => {
    assert.ok(error instanceof OfficeError, `expected an OfficeError, got ${error}`);
    assert.equal(error.reason, reason, error.message);
    return true;
  };
}

function picture(id, { description = null, name = 'Picture 1' } = {}) {
  return `<w:r><w:drawing><wp:inline><wp:extent cx="1" cy="1"/><wp:docPr id="1" name="${name}"${description === null ? '' : ` descr="${description}"`}/>`
    + `<a:graphic><a:graphicData uri="${DRAWING}/picture"><pic:pic><pic:blipFill><a:blip r:embed="${id}"/></pic:blipFill></pic:pic></a:graphicData>`
    + '</a:graphic></wp:inline></w:drawing></w:r>';
}

const graphic = (uri, content) => `<w:r><w:drawing><wp:inline><wp:docPr id="2" name="Object"/><a:graphic><a:graphicData uri="${uri}">${content}`
  + '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';

test('the document part is the one _rels/.rels names, else word/document.xml', async () => {
  const named = await leavesOf(p(r('Named.')), { main: 'word/main.xml' });
  const fallback = await leavesOf(p(r('Fallback.')), { packageRels: false });

  assert.deepEqual([texts(named), texts(fallback)], [['Named.'], ['Fallback.']]);
});

test('strict and transitional documents read alike, whatever their prefix', async () => {
  const styles = style('Heading1', 'heading 1');
  const transitional = await leavesOf(p(r('Cover', '<w:b/>'), '<w:pStyle w:val="Heading1"/>') + p(r('Text', '<w:i w:val="1"/>')), { styles });
  const strict = await leavesOf(p(r('Cover', '<x:b/>'), '<x:pStyle x:val="Heading1"/>').replaceAll('w:', 'x:') + p(r('Text', '<x:i x:val="true"/>'))
    .replaceAll('w:', 'x:'), { styles: styles.replaceAll('w:', 'x:'), strict: true });

  assert.deepEqual(transitional.map((leaf) => [leaf.type, leaf.runs]), [
    ['heading', [{ text: 'Cover', strong: true }]], ['paragraph', [{ text: 'Text', em: true }]],
  ]);
  assert.deepEqual(strict, transitional);
});

test('content controls, custom XML and smart tags are read through, as blocks and inline', async () => {
  const body = '<w:sdt><w:sdtPr><w:alias w:val="Office"/></w:sdtPr><w:sdtContent>' + p(r('In a control.')) + '</w:sdtContent></w:sdt>'
    + '<w:customXml w:element="clause">' + p(r('In custom XML.')) + '</w:customXml>'
    + p(`<w:smartTag w:element="place">${r('Leeds')}</w:smartTag>${r(', ')}<w:sdt><w:sdtContent>${r('West Yorkshire')}</w:sdtContent></w:sdt>`);

  assert.deepEqual(texts(await leavesOf(body)), ['In a control.', 'In custom XML.', 'Leeds, West Yorkshire']);
});

test('Alternate Content reads its fallback when present, else its first choice', async () => {
  const alternate = (choices, fallback) => `<mc:AlternateContent>${choices.map((choice) => `<mc:Choice Requires="w14">${r(choice)}</mc:Choice>`).join('')}`
    + `${fallback === null ? '' : `<mc:Fallback>${r(fallback)}</mc:Fallback>`}</mc:AlternateContent>`;

  assert.deepEqual(texts(await leavesOf(p(alternate(['new'], 'old')) + p(alternate(['first', 'second'], null)))), ['old', 'first']);
});

test('headings come from the outline level on the paragraph or its style chain, the style\'s name or Title, capped at 6', async () => {
  const styles = style('Normal', 'Normal', { isDefault: true }) + style('Base', 'Base', { properties: '<w:outlineLvl w:val="2"/>' })
    + style('Derived', 'Derived', { basedOn: 'Base' }) + style('H4', 'heading 4') + style('Title', 'Title') + style('H8', 'Heading 8')
    + style('Body', 'Body', { properties: '<w:outlineLvl w:val="9"/>' });
  const body = p(r('Own level'), '<w:outlineLvl w:val="1"/>') + p(r('Through basedOn'), '<w:pStyle w:val="Derived"/>')
    + p(r('By name'), '<w:pStyle w:val="H4"/>') + p(r('By title'), '<w:pStyle w:val="Title"/>') + p(r('Capped name'), '<w:pStyle w:val="H8"/>')
    + p(r('Capped level'), '<w:outlineLvl w:val="7"/>') + p(r('Body text'), '<w:pStyle w:val="Body"/>') + p(r('Plain'));

  const leaves = await leavesOf(body, { styles });

  assert.deepEqual(leaves.map((leaf) => [leaf.type, leaf.level]), [
    ['heading', 2], ['heading', 3], ['heading', 4], ['heading', 1], ['heading', 6], ['heading', 6], ['paragraph', undefined], ['paragraph', undefined],
  ]);
});

const numbering = abstract(0, [level(0, 'decimal'), level(1, 'lowerLetter'), level(2, 'lowerRoman', 4)]) + abstract(1, [level(0, 'bullet')])
  + abstract(2, [level(0, 'upperLetter'), level(1, 'upperRoman')]) + abstract(3, [level(0, 'decimalZero', 7)])
  + num(1, 0) + num(2, 1) + num(3, 2, '<w:lvlOverride w:ilvl="0"><w:startOverride w:val="3"/></w:lvlOverride>') + num(4, 3) + num(5, 0);

test('a numId of 0, or one the numbering part doesn\'t define, isn\'t a list item', async () => {
  const leaves = await leavesOf(p(r('Zero'), numbered(0)) + p(r('Undefined'), numbered(9)), { numbering });

  assert.deepEqual(leaves.map((leaf) => leaf.containers), [[], []]);
});

test('each level\'s format gives its list\'s style: bullets, 1, a, i, A and I, other formats numbered 1', async () => {
  const body = p(r('Bullet'), numbered(2)) + p(r('x'), '') + p(r('Decimal'), numbered(1)) + p(r('Letter'), numbered(1, 1))
    + p(r('Roman'), numbered(1, 2)) + p(r('x')) + p(r('Capital'), numbered(3)) + p(r('Capital roman'), numbered(3, 1)) + p(r('x'))
    + p(r('Zero-padded'), numbered(4));

  const leaves = (await leavesOf(body, { numbering })).filter((leaf) => leaf.containers.length > 0);

  assert.deepEqual(lists(leaves), ['bullet', '11', '11 > a1', '11 > a1 > i4', 'A3', 'A3 > I1', '17']);
});

test('items count per numId and level from start or startOverride, an item resetting the deeper levels\' counts', async () => {
  const body = p(r('One'), numbered(1)) + p(r('One a'), numbered(1, 1)) + p(r('One b'), numbered(1, 1)) + p(r('Two'), numbered(1))
    + p(r('Two a'), numbered(1, 1)) + p(r('Between')) + p(r('Three'), numbered(1)) + p(r('Other list'), numbered(5)) + p(r('Between'))
    + p(r('C'), numbered(3)) + p(r('D'), numbered(3));

  const leaves = (await leavesOf(body, { numbering })).filter((leaf) => leaf.containers.length > 0);

  assert.deepEqual(lists(leaves), ['11', '11 > a1', '11 > a1', '11', '11 > a1', '13', '11', 'A3', 'A3']);
});

test('consecutive items share their list, a deeper item nests in the item before it, and another paragraph or a table ends the list', async () => {
  const table = '<w:tbl><w:tr><w:tc>' + p(r('Cell')) + '</w:tc></w:tr></w:tbl>';
  const body = p(r('One'), numbered(2)) + p(r('Two'), numbered(2)) + p(r('Two a'), numbered(1, 1)) + p(r('Three'), numbered(2))
    + p(r('Plain')) + p(r('Four'), numbered(2)) + table + p(r('Five'), numbered(2));

  const leaves = await leavesOf(body, { numbering });
  const [one, two, twoA, three, , four, , five] = leaves;

  assert.equal(one.containers[0], two.containers[0]);
  assert.notEqual(one.containers[1], two.containers[1]);
  assert.deepEqual(twoA.containers.slice(0, 2), two.containers);
  assert.equal(three.containers[0], one.containers[0]);
  assert.notEqual(four.containers[0], one.containers[0]);
  assert.notEqual(five.containers[0], four.containers[0]);
});

test('text reads tabs as spaces, line breaks, non-breaking hyphens, and a field\'s result without its code', async () => {
  const body = p('<w:r><w:t>Policy:</w:t><w:tab/><w:t>PC</w:t><w:noBreakHyphen/><w:t>42</w:t><w:br/><w:t>Renews</w:t><w:cr/>'
    + '<w:t>yearly</w:t><w:br w:type="page"/><w:br w:type="column"/></w:r>'
    + '<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText> DATE </w:instrText></w:r><w:r><w:t>hidden code</w:t></w:r>'
    + '<w:r><w:fldChar w:fldCharType="separate"/></w:r>' + r(' on 4 March') + '<w:r><w:fldChar w:fldCharType="end"/></w:r>'
    + `<w:fldSimple w:instr=" PAGE ">${r(', page 2')}</w:fldSimple>`);

  assert.deepEqual(await runsOf(body), [
    { text: 'Policy: PC-42' }, { text: '\n', break: true }, { text: 'Renews' }, { text: '\n', break: true }, { text: 'yearly on 4 March, page 2' },
  ]);
});

test('deleted text, footnote references and bookmarks are left out', async () => {
  const body = p(`<w:bookmarkStart w:id="0" w:name="about"/>${r('About')}<w:bookmarkEnd w:id="0"/>`
    + '<w:r><w:delText>gone</w:delText></w:r><w:r><w:rPr><w:rStyle w:val="FootnoteReference"/></w:rPr><w:footnoteReference w:id="1"/></w:r>'
    + '<w:r><w:endnoteReference w:id="1"/></w:r>' + r(' us'));

  assert.deepEqual(await runsOf(body), [{ text: 'About us' }]);
});

test('formatting is the run\'s own, a toggle with 0, false or off is off, and underline none isn\'t underlined', async () => {
  const body = p(r('bold', '<w:b/>') + r('italic', '<w:i w:val="1"/>') + r('under', '<w:u w:val="single"/>') + r('struck', '<w:strike/>')
    + r('double', '<w:dstrike w:val="true"/>') + r(' plain', '<w:b w:val="0"/><w:i w:val="false"/><w:strike w:val="off"/><w:u w:val="none"/>')
    + r(' styled', '<w:rStyle w:val="Strong"/>'));

  assert.deepEqual(await runsOf(body), [
    { text: 'bold', strong: true }, { text: 'italic', em: true }, { text: 'under', underline: true }, { text: 'struckdouble', strike: true },
    { text: ' plain styled' },
  ]);
});

test('a link\'s address is its relationship\'s external target, or its #anchor', async () => {
  const links = [relationship('rIdLink', 'hyperlink', 'https://example.com/claims', true)];
  const body = p(`<w:hyperlink r:id="rIdLink">${r('Claim online')}</w:hyperlink>${r(' or see ')}<w:hyperlink w:anchor="about">${r('About')}</w:hyperlink>`);

  assert.deepEqual(await runsOf(body, { links }), [
    { text: 'Claim online', link: 'https://example.com/claims' }, { text: ' or see ' }, { text: 'About', link: '#about' },
  ]);
});

test('an equation reads as its text', async () => {
  const body = p(`${r('Pay ')}<m:oMathPara><m:oMath><m:r><m:t>fees</m:t></m:r><m:r><m:t> − excess</m:t></m:r></m:oMath></m:oMathPara>`);

  assert.deepEqual(await runsOf(body), [{ text: 'Pay fees − excess' }]);
});

test('a picture by DrawingML or VML is an image run of its part, its description else its file name, with its part\'s CRC-32', async () => {
  const links = [relationship('rIdLogo', 'image', 'media/logo.png'), relationship('rIdOld', 'image', 'media/old.png')];
  const media = [{ name: 'word/media/logo.png', data: PNG }, { name: 'word/media/old.png', data: PNG.slice(0, 10) }];
  const body = p(picture('rIdLogo', { description: 'Paws logo' })) + p(picture('rIdLogo'))
    + p('<w:r><w:pict><v:shape style="width:10pt"><v:imagedata r:id="rIdOld" o:title=""/></v:shape></w:pict></w:r>');

  const runs = (await leavesOf(body, { links, media })).map((leaf) => leaf.runs);

  assert.deepEqual(runs, [
    [{ text: 'Paws logo', image: { src: 'word/media/logo.png', title: null, crc: crc32(PNG) } }],
    [{ text: 'logo.png', image: { src: 'word/media/logo.png', title: null, crc: crc32(PNG) } }],
    [{ text: 'old.png', image: { src: 'word/media/old.png', title: null, crc: crc32(PNG.slice(0, 10)) } }],
  ]);
});

test('a drawing without a picture is a placeholder: chart, diagram, text box or shape', async () => {
  const textBox = '<wps:wsp><wps:txbx><w:txbxContent>' + p(r('Tip')) + '</w:txbxContent></wps:txbx></wps:wsp>';
  const body = p(graphic(`${DRAWING}/chart`, '<c:chart r:id="rId9"/>')) + p(graphic(`${DRAWING}/diagram`, '<dgm:relIds r:dm="rId8"/>'))
    + p(graphic('http://schemas.microsoft.com/office/word/2010/wordprocessingShape', textBox))
    + p(graphic('http://schemas.microsoft.com/office/word/2010/wordprocessingShape', '<wps:wsp><wps:spPr/></wps:wsp>'))
    + p(graphic('http://schemas.microsoft.com/office/word/2010/wordprocessingGroup', '<wpg:wgp/>'))
    + p('<w:r><w:pict><v:rect><v:textbox><w:txbxContent>' + p(r('Old tip')) + '</w:txbxContent></v:textbox></v:rect></w:pict></w:r>')
    + p('<w:r><w:pict><v:line from="0,0" to="10,0"/></w:pict></w:r>');

  const runs = (await leavesOf(body)).map((leaf) => leaf.runs);

  const kinds = ['chart', 'diagram', 'textBox', 'shape', 'shape', 'textBox', 'shape'];

  assert.deepEqual(runs, kinds.map((placeholder) => [{ text: '', placeholder }]));
});

test('a paragraph without text, pictures or placeholders is skipped', async () => {
  const leaves = await leavesOf(p('') + p(r('  ')) + p('<w:r><w:br/></w:r>') + p(r('Kept')));

  assert.deepEqual(texts(leaves), ['Kept']);
});

test('a table\'s rows are row leaves, its first a header with tblHeader, each cell\'s paragraphs joined by line breaks', async () => {
  const cell = (...paragraphs) => `<w:tc>${paragraphs.join('')}</w:tc>`;
  const nested = '<w:tbl><w:tr>' + cell(p(r('Inner one'))) + cell(p(r('Inner two'))) + '</w:tr></w:tbl>';
  const body = '<w:tbl><w:tr><w:trPr><w:tblHeader/></w:trPr>' + cell(p(r('Cover', '<w:b/>'))) + cell(p(r('Limit'))) + '</w:tr>'
    + '<w:tr>' + cell(p(r('Vet fees')), p(''), p(r('per year'))) + cell(p(r('Outer')), nested) + '</w:tr>'
    + '<w:tr><w:trPr><w:tblHeader/></w:trPr>' + cell(p(r('Not a header'))) + '</w:tr></w:tbl>';

  const leaves = await leavesOf(body);

  assert.deepEqual(leaves.map((leaf) => [leaf.type, leaf.header, leaf.cells]), [
    ['row', true, [[{ text: 'Cover', strong: true }], [{ text: 'Limit' }]]],
    ['row', false, [
      [{ text: 'Vet fees' }, { text: '\n', break: true }, { text: 'per year' }],
      [{ text: 'Outer' }, { text: '\n', break: true }, { text: 'Inner one' }, { text: '\n', break: true }, { text: 'Inner two' }],
    ]],
    ['row', false, [[{ text: 'Not a header' }]]],
  ]);
  assert.ok(leaves.every((leaf) => leaf.containers.length === 1 && leaf.containers[0] === leaves[0].containers[0]));
  assert.deepEqual(leaves[0].containers[0], { type: 'table', align: [null, null] });
});

test('a vertically merged cell\'s continuation is empty', async () => {
  const cell = (merge, text) => `<w:tc><w:tcPr>${merge}</w:tcPr>${p(r(text))}</w:tc>`;
  const body = `<w:tbl><w:tr>${cell('<w:vMerge w:val="restart"/>', '£99')}</w:tr><w:tr>${cell('<w:vMerge/>', 'hidden')}</w:tr>`
    + `<w:tr>${cell('<w:vMerge w:val="continue"/>', 'hidden')}</w:tr></w:tbl>`;

  assert.deepEqual(texts(await leavesOf(body)), [['£99'], [''], ['']]);
});

test('tracked insertions and moves to are read, deletions and moves from left out, and formatting changes ignored', async () => {
  const change = 'w:id="1" w:author="Sam"';
  const body = p(`${r('Within ')}<w:del ${change}><w:r><w:delText>90</w:delText></w:r></w:del><w:ins ${change}>${r('120')}</w:ins>${r(' days.')}`
    + `<w:moveTo ${change}>${r(' Keep copies.')}</w:moveTo>`) + p(`${r('We aim to pay.')}<w:moveFrom ${change}>${r(' Keep copies.')}</w:moveFrom>`)
    + p(r('Italic now', `<w:i/><w:rPrChange ${change}><w:rPr/></w:rPrChange>`));

  const document = await read(body);

  assert.equal(document.tracked, true);
  assert.deepEqual(texts(document.leaves), ['Within 120 days. Keep copies.', 'We aim to pay.', 'Italic now']);
  assert.deepEqual(document.leaves[2].runs, [{ text: 'Italic now', em: true }]);
});

test('a formatting change alone marks a document as tracked, and one without changes isn\'t', async () => {
  const restyled = await read(p(r('Text', '<w:b/><w:rPrChange w:id="1"><w:rPr/></w:rPrChange>')));
  const moved = await read(p(r('Text'), '<w:jc w:val="left"/><w:pPrChange w:id="2"><w:pPr/></w:pPrChange>'));
  const plain = await read(p(r('Text')));

  assert.deepEqual([restyled.tracked, moved.tracked, plain.tracked], [true, true, false]);
});

test('each leaf\'s lines are its position, and its paragraph the number of its first w:p in the body', async () => {
  const body = p(r('First')) + p('') + '<w:tbl><w:tr><w:tc>' + p(r('A')) + p(r('B')) + '</w:tc></w:tr><w:tr><w:tc>' + p(r('C')) + '</w:tc></w:tr></w:tbl>'
    + p(r('Last'));

  const leaves = await leavesOf(body);

  assert.deepEqual(leaves.map((leaf) => [leaf.lines, leaf.paragraph]), [[[1, 1], 1], [[2, 2], 3], [[3, 3], 5], [[4, 4], 6]]);
});

test('a file that isn\'t a zip, or a zip without the document part, isn\'t a Word document', async () => {
  await assert.rejects(readDocx(new TextEncoder().encode('{\\rtf1 Not Word}')), refuses('notWord'));
  await assert.rejects(readDocx(zipArchive([{ name: 'xl/workbook.xml', data: '<workbook/>' }])), refuses('notWord'));
});

test('a document with more than MAX_TEXT characters of text is refused, and one at it reads', async () => {
  const atLimit = await leavesOf(p(r('a'.repeat(MAX_TEXT - 5))) + p(r('Last.')));

  assert.equal(atLimit.length, 2);
  await assert.rejects(read(p(r('a'.repeat(MAX_TEXT - 5))) + p(r('Last!!'))), refuses('tooMuchText'));
});

const wording = (subject) => readDocx(recordedContent(office, subject, 'policy/wording.docx'));
const outline = (leaves) => leaves.map((leaf) => (leaf.type === 'heading' ? `${'#'.repeat(leaf.level)} ${runText(leaf.runs)}` : null)).filter(Boolean);

test('Start the office files: the wording\'s headings, by style, title and a custom style\'s base', async () => {
  const { leaves, tracked } = await wording('Start the office files');

  assert.equal(tracked, false);
  assert.deepEqual(outline(leaves), [
    '# Paws & Claws Policy Wording', '# 1. About this policy', '# 2. What we cover', '## 2.1 Vet fees', '## 2.2 Dental cover', '# 3. What we don\'t cover',
    '## Pre-existing conditions', '## Other exclusions', '# 4. Making a claim', '# 5. Limits and excess', '# 6. Contact us',
  ]);
});

test('Start the office files: the wording\'s lists with their styles and starts', async () => {
  const { leaves } = await wording('Start the office files');
  const items = leaves.filter((leaf) => leaf.containers.some((container) => container.type === 'list'));

  assert.deepEqual(items.map((leaf) => `${lists([leaf])}: ${runText(leaf.runs)}`), [
    'bullet: Consultations and examinations',
    'bullet: Diagnostic tests and scans',
    'bullet: Surgery and hospital stays',
    'bullet > bullet: Overnight stays of up to 10 nights',
    'bullet: Prescribed medicines',
    '11: Your pet must have a dental check every 12 months.',
    '11 > a1: The check must be with a registered vet.',
    '11 > a1 > i1: Keep the vet\'s report.',
    '11 > a1 > i1: Send it with any dental claim.',
    '11 > a1: Missed checks pause dental cover until the next check.',
    '11: Treatment must start within 30 days of diagnosis.',
    'A3: Cosmetic treatment',
    'A3: Pregnancy and giving birth',
    'A3: Food, unless your vet prescribes it',
  ]);
});

test('Start the office files: the wording\'s table, with its header and merged excess', async () => {
  const { leaves } = await wording('Start the office files');

  assert.deepEqual(texts(leaves.filter((leaf) => leaf.type === 'row')), [
    ['Cover', 'Limit', 'Excess'], ['Vet fees', '£4,000 a year', '£99 a claim'], ['Dental', '£500 a year', ''],
    ['Third-party liability, dogs only', '£1,000,000', '£250 a claim'],
  ]);
  assert.equal(leaves.find((leaf) => leaf.type === 'row').header, true);
});

test('Start the office files: the wording\'s pictures with their CRC, the EMF signature, and the chart and text box placeholders', async () => {
  const bytes = recordedContent(office, 'Start the office files', 'policy/wording.docx');
  const zip = readZip(bytes);
  const { leaves } = await readDocx(bytes);
  const special = leaves.flatMap((leaf) => leaf.runs ?? []).filter((run) => run.image !== undefined || run.placeholder !== undefined);

  assert.deepEqual(special, [
    { text: '', placeholder: 'textBox' },
    { text: '', placeholder: 'chart' },
    { text: 'Paws & Claws logo', image: { src: 'word/media/image1.png', title: null, crc: crc32(await entryBytes(zip, 'word/media/image1.png', 1e6)) } },
    {
      text: 'Signature of the managing director',
      image: { src: 'word/media/image2.emf', title: null, crc: crc32(await entryBytes(zip, 'word/media/image2.emf', 1e6)) },
    },
  ]);
});

test('Start the office files: the content control\'s paragraph, the field\'s result, the tab, the line break and the equation\'s text', async () => {
  const all = texts((await wording('Start the office files')).leaves);

  for (const text of [
    'Issued by the Leeds office for Priya Nair.', 'Issued on 4 March 2024.', 'Policy number: PC-2024-0042', 'payment = vet fees − excess',
    'Your policy runs for 12 months from the start date on your schedule.\nIt renews each year unless you tell us otherwise.',
  ]) assert.ok(all.includes(text), `expected a paragraph ${JSON.stringify(text)}`);
});

const changes = (prose) => prose.items.filter((item) => item.kind !== 'unchanged');
const segmentsOf = (item) => item.segments.map((segment) => [segment.op, runText(segment.runs)]);

test('Tighten the dental cover wording: the merged changes, in order', async () => {
  const word = wordDiff(await wording('Start the office files'), await wording('Tighten the dental cover wording'));
  const [bullet, heading, edited, bold, numberedItem, cell, logo, phone, chat] = changes(word.prose);

  assert.deepEqual([word.tracked, word.prose.status, changes(word.prose).length], [false, 'changed', 9]);
  assert.deepEqual([bullet.kind, runText(bullet.block.runs), lists([bullet.block])[0]], ['added', 'Including MRI and CT scans', 'bullet > bullet']);
  assert.deepEqual(segmentsOf(heading), [['equal', '2.2 Dental '], ['delete', 'cover'], ['insert', 'accidents and illness']]);
  assert.deepEqual(segmentsOf(edited), [
    ['equal', 'We cover dental treatment after an accident, or for gum disease '], ['insert', 'or a broken tooth '], ['equal', 'your vet diagnosed.'],
  ]);
  assert.deepEqual([bold.formatting, segmentsOf(bold)], [true, [['equal', 'Routine cleaning is not covered. Ask your vet about a dental plan.']]]);
  assert.deepEqual([numberedItem.kind, runText(numberedItem.block.runs), lists([numberedItem.block])[0]],
    ['removed', 'Missed checks pause dental cover until the next check.', '11 > a1']);
  assert.deepEqual(cell.cells.map((segments) => segments.map((segment) => [segment.op, runText(segment.runs)])), [
    [['equal', 'Dental']], [['equal', '£'], ['delete', '500'], ['insert', '750'], ['equal', ' a year']], [],
  ]);
  assert.deepEqual([logo.old.runs[0].image.crc === logo.new.runs[0].image.crc, segmentsOf(logo)],
    [false, [['delete', 'Paws & Claws logo'], ['insert', 'Paws & Claws logo in the new brand green']]]);
  assert.deepEqual(logo.segments.map(({ runs }) => runs[0].image.crc), [logo.old.runs[0].image.crc, logo.new.runs[0].image.crc]);
  assert.deepEqual([phone.kind, runText(phone.block.runs)], ['removed', 'Our phone lines are open 8am to 6pm, Monday to Friday.']);
  assert.deepEqual([chat.kind, runText(chat.block.runs)], ['added', 'Chat with us in the app at any time, day or night.']);
});

test('Add the vet\'s suggested edits: tracked, the insertion read, the deletion left out, the moved sentence in its new place only', async () => {
  const word = wordDiff(await wording('Tighten the dental cover wording'), await wording('Add the vet\'s suggested edits'));
  const [restyled, send, pay] = changes(word.prose);

  assert.deepEqual([word.tracked, changes(word.prose).length, restyled.formatting], [true, 3, true]);
  assert.equal(runText(send.new.runs), 'Send your vet\'s invoice and treatment notes within 120 days of treatment. Keep copies of what you send.');
  assert.equal(runText(pay.new.runs), 'We aim to pay within five working days of receiving everything we need.');
});

test('policy/wording-2019.docx, a Word 97 document, isn\'t a Word document Heres reads', async () => {
  await assert.rejects(readDocx(recordedContent(office, 'Add the claim form and old files', 'policy/wording-2019.docx')), refuses('notWord'));
});

test('wordDiff of an added file\'s leaves is added, and of a deleted one removed', async () => {
  const document = await wording('Start the office files');

  assert.deepEqual([wordDiff(null, document).prose.status, wordDiff(document, null).prose.status], ['added', 'removed']);
});

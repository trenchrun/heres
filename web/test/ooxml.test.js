import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  alternateContent, attribute, children, descendants, mainPart, MAX_INFLATED, OfficeError, openPackage, partBytes, partXml, pictureUrl, relationships,
} from '../js/ooxml.js';
import { parseXml } from '../js/xml.js';
import { zipArchive } from './helpers.js';

const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/relationships';
const TYPES = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13]);

const rels = (...entries) => `<Relationships xmlns="${PACKAGE}">${entries.join('')}</Relationships>`;
const relationship = (id, type, target, external = false) => `<Relationship Id="${id}" Type="${TYPES}/${type}" Target="${target}"`
  + `${external ? ' TargetMode="External"' : ''}/>`;
const pkgOf = (entries) => openPackage(zipArchive(entries));

function refuses(reason, part, line = null) {
  return (error) => {
    assert.ok(error instanceof OfficeError, `expected an OfficeError, got ${error}`);
    assert.deepEqual([error.reason, error.part, error.line], [reason, part, line], error.message);
    return true;
  };
}

test('mainPart reads the part _rels/.rels names for a type, else the fallback', async () => {
  const named = pkgOf([{ name: '_rels/.rels', data: rels(relationship('rId1', 'officeDocument', '/word/main.xml')) }]);
  const unnamed = pkgOf([{ name: 'word/document.xml', data: '<document/>' }]);

  assert.equal(await mainPart(named, 'officeDocument', 'word/document.xml'), 'word/main.xml');
  assert.equal(await mainPart(unnamed, 'officeDocument', 'word/document.xml'), 'word/document.xml');
});

test('relationships resolve relative targets against the part\'s folder, absolute ones against the root, and .. and .', async () => {
  const pkg = pkgOf([{
    name: 'word/_rels/document.xml.rels',
    data: rels(
      relationship('rId1', 'styles', 'styles.xml'),
      relationship('rId2', 'image', './media/image1.png'),
      relationship('rId3', 'customXml', '../customXml/item1.xml'),
      relationship('rId4', 'numbering', '/word/numbering.xml'),
    ),
  }]);

  const found = await relationships(pkg, 'word/document.xml');

  assert.deepEqual(Object.fromEntries(found), {
    rId1: { type: 'styles', target: 'word/styles.xml', external: false },
    rId2: { type: 'image', target: 'word/media/image1.png', external: false },
    rId3: { type: 'customXml', target: 'customXml/item1.xml', external: false },
    rId4: { type: 'numbering', target: 'word/numbering.xml', external: false },
  });
});

test('an external relationship keeps its address as written', async () => {
  const pkg = pkgOf([{ name: 'word/_rels/document.xml.rels', data: rels(relationship('rId9', 'hyperlink', 'https://example.com/a?b=1&amp;c=../d', true)) }]);

  assert.deepEqual((await relationships(pkg, 'word/document.xml')).get('rId9'), {
    type: 'hyperlink', target: 'https://example.com/a?b=1&c=../d', external: true,
  });
});

test('a part without a .rels has no relationships', async () => {
  const pkg = pkgOf([{ name: 'word/document.xml', data: '<document/>' }]);

  assert.equal((await relationships(pkg, 'word/document.xml')).size, 0);
});

test('children, descendants and attributes match local names, whatever the prefix', () => {
  const root = parseXml('<w:body xmlns:w="w" xmlns:x="x"><w:p w:rsid="1"><x:r x:val="on"><w:t>a</w:t></x:r>text<r val="plain"><t>b</t></r></w:p></w:body>');
  const [paragraph] = children(root, 'p');

  assert.deepEqual(children(paragraph).map((element) => element.name), ['r', 'r']);
  assert.deepEqual(descendants(root, 't').map((element) => element.children[0]), ['a', 'b']);
  assert.deepEqual(children(paragraph, 'r').map((run) => attribute(run, 'val')), ['on', 'plain']);
  assert.equal(attribute(paragraph, 'missing'), undefined);
});

test('alternateContent stands for its fallback\'s children when it has one, else its first choice\'s', () => {
  const both = parseXml('<mc:AlternateContent xmlns:mc="mc"><mc:Choice Requires="a"><new/></mc:Choice><mc:Choice Requires="b"><newer/></mc:Choice>'
    + '<mc:Fallback><old/><older/></mc:Fallback></mc:AlternateContent>');
  const choices = parseXml('<mc:AlternateContent xmlns:mc="mc"><mc:Choice Requires="a"><new/></mc:Choice><mc:Choice Requires="b"><newer/></mc:Choice>'
    + '</mc:AlternateContent>');

  assert.deepEqual(alternateContent(both).map((element) => element.name), ['old', 'older']);
  assert.deepEqual(alternateContent(choices).map((element) => element.name), ['new']);
});

test('a part past the budget\'s remainder rejects with tooLarge, and each part read draws on the budget', async () => {
  const pkg = pkgOf([{ name: 'a.xml', data: '<a/>' }, { name: 'b.xml', data: '<b/>', size: MAX_INFLATED - 3 }]);

  await partXml(pkg, 'a.xml');

  assert.equal(pkg.budget.left, MAX_INFLATED - 4);
  await assert.rejects(partXml(pkg, 'b.xml'), refuses('tooLarge', 'b.xml'));
});

test('partBytes past its limit rejects without drawing on the budget', async () => {
  const pkg = pkgOf([{ name: 'word/media/image1.png', data: PNG }]);

  assert.deepEqual(await partBytes(pkg, 'word/media/image1.png', PNG.length), PNG);
  await assert.rejects(partBytes(pkg, 'word/media/image1.png', PNG.length - 1), refuses('tooLarge', 'word/media/image1.png'));
  assert.equal(pkg.budget.left, MAX_INFLATED);
});

test('a missing part rejects with missing when it is read', async () => {
  const pkg = pkgOf([{ name: 'a.xml', data: '<a/>' }]);

  await assert.rejects(partXml(pkg, 'word/document.xml'), refuses('missing', 'word/document.xml'));
});

test('malformed XML rejects naming its part and line, and a DOCTYPE is refused', async () => {
  const pkg = pkgOf([
    { name: 'word/document.xml', data: '<?xml version="1.0"?>\n<document>\n<body></document>' },
    { name: 'word/styles.xml', data: '<!DOCTYPE styles [<!ENTITY a "b">]><styles/>' },
  ]);

  await assert.rejects(partXml(pkg, 'word/document.xml'), refuses('malformed', 'word/document.xml', 3));
  await assert.rejects(partXml(pkg, 'word/styles.xml'), refuses('doctype', 'word/styles.xml', 1));
});

test('openPackage refuses a file that isn\'t a zip with the zip\'s reason', () => {
  assert.throws(() => openPackage(new TextEncoder().encode('not a zip')), refuses('notZip', null));
});

test('pictureUrl gives a PNG\'s data: URL', async () => {
  const pkg = pkgOf([{ name: 'word/media/image1.png', data: PNG }]);

  assert.deepEqual(await pictureUrl(pkg, 'word/media/image1.png'), { url: `data:image/png;base64,${Buffer.from(PNG).toString('base64')}` });
});

test('pictureUrl names a format the web view can\'t show in capitals, without reading it', async () => {
  const pkg = pkgOf([{ name: 'word/media/image2.emf', data: 'EMF', size: MAX_INFLATED }]);

  assert.deepEqual(await pictureUrl(pkg, 'word/media/image2.emf'), { reason: 'format', format: 'EMF' });
});

test('pictureUrl gives tooLarge for a picture over 10 MiB, and notFound for a missing part', async () => {
  const pkg = pkgOf([{ name: 'word/media/big.png', data: PNG, size: 10 * 1024 * 1024 + 1 }]);

  assert.deepEqual(await pictureUrl(pkg, 'word/media/big.png'), { reason: 'tooLarge' });
  assert.deepEqual(await pictureUrl(pkg, 'word/media/gone.jpeg'), { reason: 'notFound', path: 'word/media/gone.jpeg' });
});

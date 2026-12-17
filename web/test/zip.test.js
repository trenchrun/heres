import { test } from 'node:test';
import assert from 'node:assert/strict';
import { deflateRawSync } from 'node:zlib';
import { entryBytes, entryText, readZip, ZipError } from '../js/zip.js';
import { loadFixtures, recordedContent, zipArchive } from './helpers.js';

const text = 'The harbour woke before the town did. '.repeat(40);
const bytesOf = (value) => new TextEncoder().encode(value);

function refuses(reason, entry = null) {
  return (error) => {
    assert.ok(error instanceof ZipError, `expected a ZipError, got ${error}`);
    assert.equal(error.reason, reason, error.message);
    assert.equal(error.entry, entry);
    return true;
  };
}

test('readZip lists stored and deflated entries by name, with their methods, sizes and data offsets', () => {
  const zip = readZip(zipArchive([{ name: 'a.txt', data: text, stored: true }, { name: 'b/c.xml', data: text }]));

  assert.deepEqual([...zip.entries.keys()], ['a.txt', 'b/c.xml']);
  const [stored, deflated] = zip.entries.values();
  assert.deepEqual([stored.method, stored.size, stored.compressedSize, stored.offset], [0, text.length, text.length, 30 + 'a.txt'.length]);
  assert.equal(deflated.method, 8);
  assert.ok(deflated.compressedSize < deflated.size);
});

test('entryBytes returns a stored entry\'s bytes and a deflated entry\'s inflated bytes', async () => {
  const zip = readZip(zipArchive([{ name: 'a.txt', data: text, stored: true }, { name: 'b.txt', data: text }]));

  assert.deepEqual(await entryBytes(zip, 'a.txt', 1e6), bytesOf(text));
  assert.deepEqual(await entryBytes(zip, 'b.txt', 1e6), bytesOf(text));
});

test('an entry name is decoded as UTF-8, and entryText decodes its bytes as UTF-8 without a byte order mark', async () => {
  const zip = readZip(zipArchive([{ name: 'Café/Ünïcode.txt', data: '\uFEFFPrix: 12 € – Größe' }]));

  assert.equal(await entryText(zip, 'Café/Ünïcode.txt', 1e6), 'Prix: 12 € – Größe');
});

test('an empty entry reads as no bytes, stored or deflated', async () => {
  const zip = readZip(zipArchive([{ name: 'stored', data: '', stored: true }, { name: 'deflated', data: '' }]));

  assert.deepEqual(await entryBytes(zip, 'stored', 0), new Uint8Array());
  assert.equal(await entryText(zip, 'deflated', 0), '');
});

test('the end of the central directory is found behind an archive comment', async () => {
  const zip = readZip(zipArchive([{ name: 'a.txt', data: 'tide' }], { comment: 'x'.repeat(65_535) }));

  assert.equal(await entryText(zip, 'a.txt', 10), 'tide');
});

test('readZip refuses bytes without an end of central directory as notZip', () => {
  assert.throws(() => readZip(bytesOf('PK not really a zip')), refuses('notZip'));
  assert.throws(() => readZip(new Uint8Array()), refuses('notZip'));
});

test('readZip refuses a central directory or local header whose signature is wrong as notZip', () => {
  const central = zipArchive([{ name: 'a.txt', data: 'tide' }]);
  central[central.length - 22 - 46 - 'a.txt'.length] = 0;
  const local = zipArchive([{ name: 'a.txt', data: 'tide' }]);
  local[0] = 0;

  assert.throws(() => readZip(central), refuses('notZip'));
  assert.throws(() => readZip(local), refuses('notZip', 'a.txt'));
});

test('readZip refuses sizes and offsets at their Zip64 marker as zip64', () => {
  assert.throws(() => readZip(zipArchive([{ name: 'big', data: 'tide', size: 0xffffffff }])), refuses('zip64', 'big'));
  assert.throws(() => readZip(zipArchive([{ name: 'far', data: 'tide', offset: 0xffffffff }])), refuses('zip64', 'far'));
  assert.throws(() => readZip(zipArchive([{ name: 'disk', data: 'tide', disk: 0xffff }])), refuses('zip64', 'disk'));
});

test('readZip refuses a count at its Zip64 marker as zip64', () => {
  const bytes = zipArchive([{ name: 'a.txt', data: 'tide' }]);
  bytes.set([0xff, 0xff, 0xff, 0xff], bytes.length - 22 + 8);

  assert.throws(() => readZip(bytes), refuses('zip64'));
});

test('readZip refuses an archive that spans disks as split', () => {
  assert.throws(() => readZip(zipArchive([{ name: 'a.txt', data: 'tide' }], { disk: 1 })), refuses('split'));
  assert.throws(() => readZip(zipArchive([{ name: 'a.txt', data: 'tide', disk: 2 }])), refuses('split', 'a.txt'));
});

test('readZip refuses an encrypted entry and a compression method other than stored and deflated', () => {
  assert.throws(() => readZip(zipArchive([{ name: 'secret', data: 'tide', flags: 0x0801 }])), refuses('encrypted', 'secret'));
  assert.throws(() => readZip(zipArchive([{ name: 'bzip2', data: 'tide', method: 12 }])), refuses('method', 'bzip2'));
});

test('entryBytes and entryText reject a name the archive doesn\'t hold as missing', async () => {
  const zip = readZip(zipArchive([{ name: 'a.txt', data: 'tide' }]));

  await assert.rejects(entryBytes(zip, 'b.txt', 10), refuses('missing', 'b.txt'));
  await assert.rejects(entryText(zip, 'A.TXT', 10), refuses('missing', 'A.TXT'));
});

test('an entry whose declared size passes the limit is refused as tooLarge, stored or deflated', async () => {
  const zip = readZip(zipArchive([{ name: 'stored', data: text, stored: true }, { name: 'deflated', data: text }]));

  await assert.rejects(entryBytes(zip, 'stored', text.length - 1), refuses('tooLarge', 'stored'));
  await assert.rejects(entryBytes(zip, 'deflated', text.length - 1), refuses('tooLarge', 'deflated'));
  assert.equal((await entryBytes(zip, 'deflated', text.length)).length, text.length);
});

test('an entry whose declared size lies is refused as tooLarge once its bytes pass the limit', async () => {
  const huge = new Uint8Array(4 * 1024 * 1024);
  const zip = readZip(zipArchive([{ name: 'bomb', data: huge, size: 10 }, { name: 'stored', data: text, stored: true, size: 10 }]));

  await assert.rejects(entryBytes(zip, 'bomb', 1024), refuses('tooLarge', 'bomb'));
  await assert.rejects(entryBytes(zip, 'stored', 1024), refuses('tooLarge', 'stored'));
});

test('an entry whose CRC-32 or size differs from the directory\'s is refused as corrupt', async () => {
  const zip = readZip(zipArchive([
    { name: 'crc', data: text, crc: 1 },
    { name: 'storedCrc', data: text, stored: true, crc: 1 },
    { name: 'size', data: text, size: text.length - 1 },
  ]));

  await assert.rejects(entryBytes(zip, 'crc', 1e6), refuses('corrupt', 'crc'));
  await assert.rejects(entryBytes(zip, 'storedCrc', 1e6), refuses('corrupt', 'storedCrc'));
  await assert.rejects(entryBytes(zip, 'size', 1e6), refuses('corrupt', 'size'));
});

test('an entry whose deflated data is truncated or not DEFLATE is refused as corrupt', async () => {
  const deflated = deflateRawSync(Buffer.from(text));
  const zip = readZip(zipArchive([
    { name: 'truncated', data: text, body: deflated.subarray(0, deflated.length - 4) },
    { name: 'garbage', data: text, body: new Uint8Array([0xff, 0xff, 0xff, 0xff]) },
  ]));

  await assert.rejects(entryBytes(zip, 'truncated', 1e6), refuses('corrupt', 'truncated'));
  await assert.rejects(entryBytes(zip, 'garbage', 1e6), refuses('corrupt', 'garbage'));
});

test('an entry whose compressed bytes run past the archive is refused as corrupt', async () => {
  const zip = readZip(zipArchive([{ name: 'a.txt', data: 'tide', stored: true, compressedSize: 1e6 }]));

  await assert.rejects(entryBytes(zip, 'a.txt', 1e7), refuses('corrupt', 'a.txt'));
});

test('the recorded budget workbook lists its parts and reads them', async () => {
  const zip = readZip(recordedContent(loadFixtures('data'), 'Update the budget', 'reports/budget.xlsx'));

  assert.deepEqual([...zip.entries.keys()], [
    '[Content_Types].xml', '_rels/.rels', 'xl/workbook.xml', 'xl/_rels/workbook.xml.rels', 'xl/sharedStrings.xml', 'xl/styles.xml',
    'xl/worksheets/sheet1.xml', 'xl/worksheets/sheet2.xml', 'xl/worksheets/sheet3.xml',
  ]);
  assert.match(await entryText(zip, 'xl/workbook.xml', 1e6), /<sheet name="Q3" sheetId="3" r:id="rId3"\/>/);
});

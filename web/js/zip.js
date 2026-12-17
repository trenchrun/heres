/** Reads zip archives: their central directory, and an entry's bytes inflated and checked against a caller's limit. */

/** @typedef {{ name: string, method: 0|8, crc: number, compressedSize: number, size: number, offset: number }} ZipEntry */
/** @typedef {{ bytes: Uint8Array, entries: Map<string, ZipEntry> }} Zip */

const END_SIGNATURE = 0x06054b50;
const CENTRAL_SIGNATURE = 0x02014b50;
const LOCAL_SIGNATURE = 0x04034b50;
const END_SIZE = 22;
const CENTRAL_SIZE = 46;
const LOCAL_SIZE = 30;
// the end record and the longest comment it can carry
const END_SEARCH = END_SIZE + 0xffff;
const ZIP64_16 = 0xffff;
const ZIP64_32 = 0xffffffff;

/** An error reading a zip: `reason` is notZip, zip64, split, encrypted, method, missing, tooLarge or corrupt; `entry` the entry concerned, else null. */
export class ZipError extends Error {
  constructor(reason, message, entry = null) {
    super(message);
    this.name = 'ZipError';
    this.reason = reason;
    this.entry = entry;
  }
}

/** Reads a zip's central directory; throws a ZipError naming what was expected, for a file that isn't a zip or uses what Heres doesn't read. */
export function readZip(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const end = endRecord(view);
  const [disk, directoryDisk, diskCount, count] = [4, 6, 8, 10].map((at) => view.getUint16(end + at, true));
  const directorySize = view.getUint32(end + 12, true);
  const directoryOffset = view.getUint32(end + 16, true);
  if ([disk, directoryDisk, diskCount, count].includes(ZIP64_16) || directorySize === ZIP64_32 || directoryOffset === ZIP64_32) {
    throw new ZipError('zip64', 'readZip: expected an archive without Zip64 records');
  }
  if (disk !== 0 || directoryDisk !== 0 || diskCount !== count) throw new ZipError('split', 'readZip: expected an archive on one disk');
  if (directoryOffset + directorySize > end) throw new ZipError('notZip', 'readZip: expected the central directory before its end record');

  const decoder = new TextDecoder();
  const entries = new Map();
  let at = directoryOffset;
  for (let index = 0; index < count; index++) {
    if (at + CENTRAL_SIZE > end || view.getUint32(at, true) !== CENTRAL_SIGNATURE) {
      throw new ZipError('notZip', `readZip: expected central directory header ${index + 1} of ${count} at byte ${at}`);
    }
    const nameLength = view.getUint16(at + 28, true);
    const name = decoder.decode(bytes.subarray(at + CENTRAL_SIZE, at + CENTRAL_SIZE + nameLength));
    const entry = centralEntry(view, at, name);
    entries.set(name, { ...entry, offset: dataOffset(view, entry.offset, name) });
    at += CENTRAL_SIZE + nameLength + view.getUint16(at + 30, true) + view.getUint16(at + 32, true);
  }
  return { bytes, entries };
}

/** An entry's bytes, inflated and checked; rejects with a ZipError for a missing entry, a size over `limit`, a bad CRC or a failed inflate. */
export async function entryBytes(zip, name, limit) {
  const entry = zip.entries.get(name);
  if (entry === undefined) throw new ZipError('missing', `entryBytes: expected an entry named ${JSON.stringify(name)}`, name);
  if (entry.size > limit) throw tooLarge(name, limit);
  if (entry.offset + entry.compressedSize > zip.bytes.length) {
    throw new ZipError('corrupt', `entryBytes: expected ${entry.compressedSize} bytes of ${name} within the archive`, name);
  }
  const data = zip.bytes.subarray(entry.offset, entry.offset + entry.compressedSize);
  if (entry.method === 0 && data.length > limit) throw tooLarge(name, limit);
  const bytes = entry.method === 0 ? data : await inflate(data, limit, name);
  if (bytes.length !== entry.size) throw new ZipError('corrupt', `entryBytes: expected ${name} to hold ${entry.size} bytes, got ${bytes.length}`, name);
  if (crc32(bytes) !== entry.crc) throw new ZipError('corrupt', `entryBytes: expected ${name}'s CRC-32 to match the directory's`, name);
  return bytes;
}

/** An entry's bytes decoded as UTF-8, a byte order mark dropped; rejects as `entryBytes` does. */
export async function entryText(zip, name, limit) {
  return new TextDecoder().decode(await entryBytes(zip, name, limit));
}

function endRecord(view) {
  for (let at = view.byteLength - END_SIZE; at >= Math.max(0, view.byteLength - END_SEARCH); at--) {
    if (view.getUint32(at, true) === END_SIGNATURE && at + END_SIZE + view.getUint16(at + 20, true) <= view.byteLength) return at;
  }
  throw new ZipError('notZip', `readZip: expected an end of central directory record in the last ${END_SEARCH} bytes`);
}

function centralEntry(view, at, name) {
  const flags = view.getUint16(at + 8, true);
  const method = view.getUint16(at + 10, true);
  const crc = view.getUint32(at + 16, true);
  const compressedSize = view.getUint32(at + 20, true);
  const size = view.getUint32(at + 24, true);
  const disk = view.getUint16(at + 34, true);
  const offset = view.getUint32(at + 42, true);
  if (compressedSize === ZIP64_32 || size === ZIP64_32 || offset === ZIP64_32 || disk === ZIP64_16) {
    throw new ZipError('zip64', `readZip: expected ${name} without Zip64 sizes`, name);
  }
  if (disk !== 0) throw new ZipError('split', `readZip: expected ${name} on the archive's one disk`, name);
  if ((flags & 1) !== 0) throw new ZipError('encrypted', `readZip: expected ${name} unencrypted`, name);
  if (method !== 0 && method !== 8) throw new ZipError('method', `readZip: expected ${name} stored or deflated, got compression method ${method}`, name);
  return { name, method, crc, compressedSize, size, offset };
}

function dataOffset(view, header, name) {
  if (header + LOCAL_SIZE > view.byteLength || view.getUint32(header, true) !== LOCAL_SIGNATURE) {
    throw new ZipError('notZip', `readZip: expected ${name}'s local header at byte ${header}`, name);
  }
  return header + LOCAL_SIZE + view.getUint16(header + 26, true) + view.getUint16(header + 28, true);
}

async function inflate(data, limit, name) {
  const stream = new DecompressionStream('deflate-raw');
  const writer = stream.writable.getWriter();
  // exactly the entry's compressed bytes: WebKit's stream throws on bytes after the DEFLATE stream's end
  writer.write(data).catch(() => {});
  writer.close().catch(() => {});
  const reader = stream.readable.getReader();
  const chunks = [];
  let total = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      if (total > limit) {
        reader.cancel().catch(() => {});
        throw tooLarge(name, limit);
      }
      chunks.push(value);
    }
  } catch (error) {
    if (error instanceof ZipError) throw error;
    throw new ZipError('corrupt', `entryBytes: expected ${name} to inflate as DEFLATE data`, name);
  }
  if (chunks.length === 1) return chunks[0];
  const bytes = new Uint8Array(total);
  let at = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, at);
    at += chunk.length;
  }
  return bytes;
}

function tooLarge(name, limit) {
  return new ZipError('tooLarge', `entryBytes: expected ${name} to hold at most ${limit} bytes`, name);
}

let crcTable = null;

function crc32(bytes) {
  crcTable ??= Int32Array.from({ length: 256 }, (_, byte) => {
    let crc = byte;
    for (let bit = 0; bit < 8; bit++) crc = crc & 1 ? 0xedb88320 ^ (crc >>> 1) : crc >>> 1;
    return crc;
  });
  let crc = -1;
  for (let index = 0; index < bytes.length; index++) crc = crcTable[(crc ^ bytes[index]) & 0xff] ^ (crc >>> 8);
  return (crc ^ -1) >>> 0;
}

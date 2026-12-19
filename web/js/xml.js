/** A non-validating XML reader: a tokenizer that checks names and nesting as it goes, and a tree builder on it. Refuses a DOCTYPE. */

/** @typedef {({ type: 'open', name: string, prefix: string|null, attributes: Map<string, string>, selfClosing: boolean }
             | { type: 'close', name: string, prefix: string|null } | { type: 'text', text: string }) & { start: number }} XmlToken
               start: the offset of the tag's < or of the text's first character, before references are decoded */
/** @typedef {{ name: string, prefix: string|null, attributes: Map<string, string>, children: (XmlElement|string)[] }} XmlElement */

const NAME_START = 'A-Za-z_\\u00C0-\\uFFFF';
const NAME_PART = `[${NAME_START}][\\w.\\-\\u00B7\\u00C0-\\uFFFF]*`;
const NAME = `${NAME_PART}(?::${NAME_PART})?`;
const START_TAG = new RegExp(`<(${NAME})`, 'y');
const ATTRIBUTE = new RegExp(`\\s+(${NAME})\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, 'y');
const TAG_END = /\s*(\/?)>/y;
const END_TAG = new RegExp(`</(${NAME})\\s*>`, 'y');
const REFERENCE = /&(?:#x([0-9A-Fa-f]+)|#([0-9]+)|([A-Za-z_][\w.-]*));/y;
const ENTITIES = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" };
const NOT_SPACE = /[^ \t\r\n]/;

/** An error reading XML: `reason` is doctype or malformed, `line` the line from 1 where it was found. */
export class XmlError extends Error {
  constructor(reason, message, line) {
    super(`${message} on line ${line}`);
    this.name = 'XmlError';
    this.reason = reason;
    this.line = line;
  }
}

/** Yields a document's tokens in order: names without their prefix, attributes by their qualified name, text with references decoded. */
export function* xmlTokens(text) {
  const fail = (at, message, reason = 'malformed') => new XmlError(reason, message, lineAt(text, at));
  const open = [];
  let rooted = false;
  let at = 0;
  while (at < text.length) {
    const tag = text.indexOf('<', at);
    const end = tag === -1 ? text.length : tag;
    if (end > at) {
      if (open.length > 0) yield { type: 'text', text: decoded(text, at, end, fail), start: at };
      else {
        const stray = text.slice(at, end).search(NOT_SPACE);
        if (stray !== -1) throw fail(at + stray, `expected nothing but space ${rooted ? 'after' : 'before'} the root element`);
      }
    }
    if (tag === -1) break;

    if (text.startsWith('<?', tag)) {
      at = closing(text, tag, '?>', fail, 'a processing instruction');
    } else if (text.startsWith('<!--', tag)) {
      at = closing(text, tag, '-->', fail, 'a comment');
    } else if (text.startsWith('<![CDATA[', tag)) {
      if (open.length === 0) throw fail(tag, `expected CDATA inside the root element${rooted ? ', not after the root' : ''}`);
      at = closing(text, tag, ']]>', fail, 'CDATA');
      yield { type: 'text', text: text.slice(tag + 9, at - 3), start: tag + 9 };
    } else if (text.startsWith('<!DOCTYPE', tag)) {
      throw fail(tag, "expected no DOCTYPE, which Heres doesn't read", 'doctype');
    } else if (text.startsWith('</', tag)) {
      END_TAG.lastIndex = tag;
      const match = END_TAG.exec(text);
      if (match === null) throw fail(tag, 'expected an end tag such as </name>');
      const expected = open.pop();
      if (match[1] !== expected) {
        throw fail(tag, expected === undefined ? `expected no </${match[1]}> outside an element` : `expected </${expected}>, got </${match[1]}>`);
      }
      at = END_TAG.lastIndex;
      yield { type: 'close', ...qualified(match[1]), start: tag };
    } else {
      if (rooted && open.length === 0) throw fail(tag, 'expected nothing after the root element, got a second element');
      START_TAG.lastIndex = tag;
      const match = START_TAG.exec(text);
      if (match === null) throw fail(tag, 'expected a tag name after <');
      const attributes = new Map();
      at = START_TAG.lastIndex;
      for (;;) {
        ATTRIBUTE.lastIndex = at;
        const attribute = ATTRIBUTE.exec(text);
        if (attribute === null) break;
        const quoted = attribute[2] ?? attribute[3];
        const valueStart = ATTRIBUTE.lastIndex - quoted.length - 1;
        if (quoted.includes('<')) throw fail(valueStart + quoted.indexOf('<'), `expected no < in the value of ${attribute[1]}`);
        attributes.set(attribute[1], decoded(text, valueStart, valueStart + quoted.length, fail));
        at = ATTRIBUTE.lastIndex;
      }
      TAG_END.lastIndex = at;
      const close = TAG_END.exec(text);
      if (close === null) throw fail(Math.min(at, text.length), `expected an attribute, /> or > in <${match[1]}>`);
      at = TAG_END.lastIndex;
      const selfClosing = close[1] === '/';
      rooted = true;
      if (!selfClosing) open.push(match[1]);
      yield { type: 'open', ...qualified(match[1]), attributes, selfClosing, start: tag };
    }
  }
  if (open.length > 0) throw fail(text.length, `expected </${open.at(-1)}> before the end of the document`);
  if (!rooted) throw fail(text.length, 'expected a root element');
}

/** Builds a document's root element from its tokens; throws an XmlError naming what was expected and the line for malformed input. */
export function parseXml(text) {
  const stack = [{ children: [] }];
  for (const token of xmlTokens(text)) {
    const { children } = stack.at(-1);
    if (token.type === 'text') {
      if (typeof children.at(-1) === 'string') children[children.length - 1] += token.text;
      else children.push(token.text);
    } else if (token.type === 'open') {
      const element = { name: token.name, prefix: token.prefix, attributes: token.attributes, children: [] };
      children.push(element);
      if (!token.selfClosing) stack.push(element);
    } else {
      stack.pop();
    }
  }
  return stack[0].children.find((child) => typeof child !== 'string');
}

/** The text of an element's descendants in document order. */
export function textOf(element) {
  return element.children.map((child) => (typeof child === 'string' ? child : textOf(child))).join('');
}

function qualified(name) {
  const colon = name.indexOf(':');
  return colon === -1 ? { name, prefix: null } : { name: name.slice(colon + 1), prefix: name.slice(0, colon) };
}

function closing(text, start, marker, fail, what) {
  const end = text.indexOf(marker, start);
  if (end === -1) throw fail(start, `expected ${marker} closing ${what}`);
  return end + marker.length;
}

function decoded(text, start, end, fail) {
  const raw = text.slice(start, end);
  if (!raw.includes('&')) return lineFeeds(raw);
  let result = '';
  let at = 0;
  for (let amp = raw.indexOf('&'); amp !== -1; amp = raw.indexOf('&', at)) {
    result += lineFeeds(raw.slice(at, amp));
    REFERENCE.lastIndex = amp;
    const match = REFERENCE.exec(raw);
    if (match === null) throw fail(start + amp, 'expected a reference such as &amp; or &#38; ending in ;');
    if (match[3] !== undefined) {
      if (!Object.hasOwn(ENTITIES, match[3])) throw fail(start + amp, `expected a predefined entity, got the undefined &${match[3]};`);
      result += ENTITIES[match[3]];
    } else {
      const code = match[1] !== undefined ? parseInt(match[1], 16) : Number(match[2]);
      if (code === 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) {
        throw fail(start + amp, `expected a character reference to a character, got ${match[0]}`);
      }
      result += String.fromCodePoint(code);
    }
    at = REFERENCE.lastIndex;
  }
  return result + lineFeeds(raw.slice(at));
}

function lineFeeds(raw) {
  return raw.includes('\r') ? raw.replace(/\r\n?/g, '\n') : raw;
}

function lineAt(text, offset) {
  let line = 1;
  for (let at = text.indexOf('\n'); at !== -1 && at < offset; at = text.indexOf('\n', at + 1)) line++;
  return line;
}

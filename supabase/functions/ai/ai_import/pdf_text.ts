/**
 * How many characters of text a PDF shows, roughly, or null when it shows
 * none that can be found: a scan, or a file this simple reader can't follow.
 * Ported from `estimatePdfTextChars` in `packages/import_pipeline`
 * (`pdf_text.dart`); keep the two counting alike.
 *
 * Reads each page content stream (`BT` … `ET`), undoing the usual filters
 * (FlateDecode, ASCII85Decode, ASCIIHexDecode), and counts the characters in
 * its text strings. It's an estimate of how much the model will have to
 * write back, not a text extractor. The file is untrusted, so each stream's
 * output is capped, and anything that doesn't decode is skipped.
 */
export async function estimatePdfTextChars(bytes: Uint8Array): Promise<number | null> {
  const text = latin1(bytes);
  let total = 0;
  let found = false;
  let from = 0;
  while (true) {
    STREAM_START.lastIndex = from;
    const keyword = STREAM_START.exec(text);
    if (!keyword) break;
    const at = keyword.index;
    const dataStart = at + keyword[0].length;
    const dataEnd = text.indexOf('endstream', dataStart);
    if (dataEnd < 0) break;
    const objStart = text.lastIndexOf(' obj', at);
    const dict = text.substring(objStart < from ? from : objStart, at);
    from = dataEnd + 'endstream'.length;
    if (dict.includes('/Image') || dict.includes('/Length1') || dict.includes('/FontFile')) continue;
    // The line break before "endstream" isn't part of the data, and a strict
    // inflater refuses it as trailing bytes.
    let dataStop = dataEnd;
    if (dataStop > dataStart && text[dataStop - 1] === '\n') dataStop--;
    if (dataStop > dataStart && text[dataStop - 1] === '\r') dataStop--;
    const decoded = await decode(bytes.subarray(dataStart, dataStop), dict);
    if (!decoded) continue;
    const content = latin1(decoded);
    if (!/\bBT\b[\s\S]*?\bET\b/.test(content)) continue;
    found = true;
    total += textChars(content);
  }
  return found ? total : null;
}

/** A content stream bigger than this decoded is left uncounted. */
const MAX_STREAM_BYTES = 8 * 1024 * 1024;

const STREAM_START = /stream\r?\n/g;

function latin1(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    out += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return out;
}

const hexLength = (hex: string) => Math.floor(hex.replace(/\s/g, '').length / 2);

/** A literal string's length with its escapes counted as one character. */
const unescapedLength = (s: string) => s.replace(/\\(?:[0-7]{1,3}|.)/g, 'x').length;

function textChars(content: string): number {
  let n = 0;
  for (const block of content.matchAll(/\bBT\b[\s\S]*?\bET\b/g)) {
    const b = block[0];
    for (const m of b.matchAll(/\(((?:\\.|[^\\)])*)\)\s*(?:Tj|TJ|'|")|\[([^\]]*)\]\s*TJ/g)) {
      if (m[1] !== undefined) {
        n += unescapedLength(m[1]);
      } else {
        for (const p of m[2].matchAll(/\(((?:\\.|[^\\)])*)\)/g)) n += unescapedLength(p[1]);
        for (const h of m[2].matchAll(/<([0-9A-Fa-f\s]*)>/g)) n += hexLength(h[1]);
      }
    }
    // Hex strings shown on their own: <0041> Tj.
    for (const h of b.matchAll(/<([0-9A-Fa-f\s]+)>\s*Tj/g)) n += hexLength(h[1]);
  }
  return n;
}

async function decode(data: Uint8Array, dict: string): Promise<Uint8Array | null> {
  const at = dict.lastIndexOf('/Filter');
  const filters = at < 0 ? [] : [
    ...dict.substring(at).matchAll(
      /\/(FlateDecode|Fl|ASCII85Decode|A85|ASCIIHexDecode|AHx|[A-Za-z0-9]+Decode)\b/g,
    ),
  ]
    .map((m) => m[1]);
  let out: Uint8Array | null = data;
  for (const f of filters) {
    if (!out) return null;
    switch (f) {
      case 'FlateDecode':
      case 'Fl':
        out = await inflate(out);
        break;
      case 'ASCII85Decode':
      case 'A85':
        out = ascii85(out);
        break;
      case 'ASCIIHexDecode':
      case 'AHx':
        out = asciiHex(out);
        break;
      default:
        return null;
    }
  }
  return out;
}

async function inflate(data: Uint8Array): Promise<Uint8Array | null> {
  try {
    const stream = new Blob([data]).stream().pipeThrough(new DecompressionStream('deflate'));
    const reader = stream.getReader();
    const chunks: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.length;
      if (size >= MAX_STREAM_BYTES) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
    const out = new Uint8Array(size);
    let offset = 0;
    for (const c of chunks) {
      out.set(c, offset);
      offset += c.length;
    }
    return out;
  } catch {
    return null;
  }
}

function ascii85(data: Uint8Array): Uint8Array | null {
  const out: number[] = [];
  const group: number[] = [];
  const flush = (count: number) => {
    let value = 0;
    for (const d of group) value = value * 85 + d;
    const bytes = [(value >>> 24) & 0xff, (value >>> 16) & 0xff, (value >>> 8) & 0xff, value & 0xff];
    out.push(...bytes.slice(0, count));
  };
  for (const c of data) {
    if (c === 0x7e) break; // "~>" ends the data.
    if (c <= 0x20) continue;
    if (c === 0x7a && group.length === 0) {
      out.push(0, 0, 0, 0); // "z" is four zero bytes.
      continue;
    }
    if (c < 0x21 || c > 0x75) return null;
    group.push(c - 0x21);
    if (group.length === 5) {
      flush(4);
      group.length = 0;
    }
  }
  if (group.length === 1) return null;
  if (group.length > 0) {
    const n = group.length - 1;
    while (group.length < 5) group.push(84);
    flush(n);
  }
  return new Uint8Array(out);
}

function asciiHex(data: Uint8Array): Uint8Array | null {
  const digits = latin1(data).split('>')[0].replace(/\s/g, '');
  if (!/^[0-9A-Fa-f]*$/.test(digits)) return null;
  const padded = digits.length % 2 ? `${digits}0` : digits;
  const out = new Uint8Array(padded.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(padded.substring(i * 2, i * 2 + 2), 16);
  return out;
}

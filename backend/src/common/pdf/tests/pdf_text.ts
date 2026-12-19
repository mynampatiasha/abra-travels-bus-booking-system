import { inflateSync } from 'node:zlib';

/*
 * Reads the text back out of a PDF that pdfkit made, for tests: the content stream of each page is
 * inflated, every text-showing operator is decoded through its font's ToUnicode map. Each text
 * block (BT..ET) becomes one line, so a value drawn in one call ("₹1,760.00") reads back whole.
 * Made for pdfkit's own output (no object streams, embedded CID fonts), not for any PDF.
 */

interface PdfObject {
  dict: string;
  stream: Buffer | null;
}

function readObjects(pdf: Buffer): Map<number, PdfObject> {
  const text = pdf.toString('latin1');
  const objects = new Map<number, PdfObject>();
  const re = /(\d+) 0 obj\b/g;
  let match: RegExpExecArray | null;
  while ((match = re.exec(text))) {
    const start = match.index + match[0].length;
    const end = text.indexOf('endobj', start);
    if (end < 0) break;
    const body = text.slice(start, end);
    const streamAt = body.indexOf('stream');
    let dict = body;
    let stream: Buffer | null = null;
    if (streamAt >= 0 && /<<[\s\S]*>>\s*$/.test(body.slice(0, streamAt))) {
      dict = body.slice(0, streamAt);
      let dataStart = start + streamAt + 'stream'.length;
      if (text[dataStart] === '\r') dataStart++;
      if (text[dataStart] === '\n') dataStart++;
      const lengthMatch = /\/Length (\d+)(?! \d+ R)/.exec(dict);
      const dataEnd = lengthMatch ? dataStart + Number(lengthMatch[1]) : text.indexOf('endstream', dataStart);
      const raw = pdf.subarray(dataStart, dataEnd);
      stream = /\/FlateDecode/.test(dict) ? inflateSync(raw) : raw;
    }
    objects.set(Number(match[1]), { dict, stream });
    re.lastIndex = end;
  }
  return objects;
}

function utf16(hex: string): string {
  let out = '';
  for (let i = 0; i + 4 <= hex.length; i += 4) out += String.fromCharCode(parseInt(hex.slice(i, i + 4), 16));
  return out;
}

function readCmap(cmap: string): Map<number, string> {
  const map = new Map<number, string>();
  for (const block of cmap.matchAll(/beginbfchar([\s\S]*?)endbfchar/g)) {
    for (const [, src, dst] of (block[1] ?? '').matchAll(/<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]*)>/g)) {
      map.set(parseInt(src!, 16), utf16(dst!));
    }
  }
  for (const block of cmap.matchAll(/beginbfrange([\s\S]*?)endbfrange/g)) {
    const body = block[1] ?? '';
    for (const [, lo, hi, rest] of body.matchAll(/<([0-9a-fA-F]+)>\s*<([0-9a-fA-F]+)>\s*(\[[^\]]*\]|<[0-9a-fA-F]+>)/g)) {
      const from = parseInt(lo!, 16);
      const to = parseInt(hi!, 16);
      if (rest!.startsWith('[')) {
        const items = [...rest!.matchAll(/<([0-9a-fA-F]*)>/g)].map((m) => utf16(m[1]!));
        items.forEach((value, i) => map.set(from + i, value));
      } else {
        const base = utf16(rest!.slice(1, -1));
        for (let code = from; code <= to; code++) {
          map.set(code, base.slice(0, -1) + String.fromCharCode(base.charCodeAt(base.length - 1) + (code - from)));
        }
      }
    }
  }
  return map;
}

function refOf(dict: string, key: string): number | null {
  const m = new RegExp(`/${key} (\\d+) 0 R`).exec(dict);
  return m ? Number(m[1]) : null;
}

/** The text of each page, in drawing order, one text block per line. */
export function pdfPagesText(pdf: Buffer): string[] {
  const objects = readObjects(pdf);
  const cmapOf = new Map<number, Map<number, string>>();
  const fontMap = (fontRef: number): Map<number, string> => {
    let cached = cmapOf.get(fontRef);
    if (!cached) {
      const font = objects.get(fontRef);
      const toUnicode = font ? refOf(font.dict, 'ToUnicode') : null;
      const stream = toUnicode !== null ? objects.get(toUnicode)?.stream : null;
      cached = stream ? readCmap(stream.toString('latin1')) : new Map();
      cmapOf.set(fontRef, cached);
    }
    return cached;
  };

  const pages: string[] = [];
  for (const [, page] of objects) {
    if (!/\/Type \/Page\b(?!s)/.test(page.dict)) continue;
    const contents = refOf(page.dict, 'Contents');
    const resourcesRef = refOf(page.dict, 'Resources');
    const resources = resourcesRef !== null ? (objects.get(resourcesRef)?.dict ?? '') : page.dict;
    const fontsBlock = /\/Font\s*<<([\s\S]*?)>>/.exec(resources)?.[1] ?? '';
    const fonts = new Map<string, number>();
    for (const [, name, ref] of fontsBlock.matchAll(/\/(\S+?) (\d+) 0 R/g)) fonts.set(name!, Number(ref));
    const content = contents !== null ? (objects.get(contents)?.stream?.toString('latin1') ?? '') : '';

    const lines: string[] = [];
    let current = '';
    let cmap = new Map<number, string>();
    const decode = (hex: string) => {
      let out = '';
      for (let i = 0; i + 4 <= hex.length; i += 4) out += cmap.get(parseInt(hex.slice(i, i + 4), 16)) ?? '';
      return out;
    };
    const tokens = content.matchAll(/\/(\S+) [\d.]+ Tf|\[((?:[^\]])*)\]\s*TJ|<([0-9a-fA-F]*)>\s*Tj|\bBT\b|\bET\b/g);
    for (const token of tokens) {
      if (token[1] !== undefined) {
        const ref = fonts.get(token[1]);
        cmap = ref !== undefined ? fontMap(ref) : new Map();
      } else if (token[2] !== undefined) {
        for (const [, hex] of token[2].matchAll(/<([0-9a-fA-F]*)>/g)) current += decode(hex!);
      } else if (token[3] !== undefined) {
        current += decode(token[3]);
      } else if (token[0] === 'ET') {
        if (current) lines.push(current);
        current = '';
      }
    }
    pages.push(lines.join('\n'));
  }
  return pages;
}

/** All the text of the document. */
export function pdfText(pdf: Buffer): string {
  return pdfPagesText(pdf).join('\n');
}

/** How many pages the document has. */
export function pdfPageCount(pdf: Buffer): number {
  return (pdf.toString('latin1').match(/\/Type \/Page\b(?!s)/g) ?? []).length;
}

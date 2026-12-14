import fs from 'node:fs';
import path from 'node:path';

export type BandwidthHit = {
  file: string;
  index: number;
  snippet: string;
};

const CALL_NAMES = new Set(['invalidateQueries', 'refetchQueries']);

export function hitKey(hit: BandwidthHit): string {
  return `${hit.file}#${hit.index} ${hit.snippet}`;
}

export function hitsFromSource(file: string, source: string): BandwidthHit[] {
  const text = file.endsWith('.vue') ? vueScript(source) : source;
  const counts = new Map<string, number>();
  return collectSnippets(text).map((snippet) => {
    const index = counts.get(snippet) ?? 0;
    counts.set(snippet, index + 1);
    return { file, index, snippet };
  });
}

/** `webRoot` is the `web/` directory. Hits use paths relative to that directory. */
export function scanBandwidthHits(webRoot: string): BandwidthHit[] {
  const srcRoot = path.join(webRoot, 'src');
  const files: string[] = [];
  walkSources(srcRoot, files);
  const hits: BandwidthHit[] = [];
  for (const filePath of files) {
    const rel = path.relative(webRoot, filePath).split(path.sep).join('/');
    const source = fs.readFileSync(filePath, 'utf8');
    hits.push(...hitsFromSource(rel, source));
  }
  return hits;
}

function walkSources(dir: string, out: string[]): void {
  if (!fs.existsSync(dir)) return;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    if (ent.name === 'node_modules' || ent.name === 'dist') continue;
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) {
      walkSources(full, out);
      continue;
    }
    if (!ent.isFile()) continue;
    if (!full.endsWith('.ts') && !full.endsWith('.vue')) continue;
    if (/\.(spec|test)\.[tj]sx?$/.test(ent.name) || /\.(spec|test)\.vue$/.test(ent.name)) continue;
    out.push(full);
  }
}

function vueScript(source: string): string {
  const blocks: string[] = [];
  const re = /<script\b[^>]*>([\s\S]*?)<\/script>/gi;
  for (const match of source.matchAll(re)) {
    blocks.push(match[1] ?? '');
  }
  return blocks.join('\n');
}

function collectSnippets(source: string): string[] {
  const snippets: string[] = [];
  const n = source.length;
  let i = 0;
  while (i < n) {
    if (source.startsWith('//', i)) {
      const nl = source.indexOf('\n', i);
      i = nl === -1 ? n : nl + 1;
      continue;
    }
    if (source.startsWith('/*', i)) {
      const end = source.indexOf('*/', i + 2);
      i = end === -1 ? n : end + 2;
      continue;
    }
    const quote = source[i];
    if (quote === "'" || quote === '"' || quote === '`') {
      i = skipString(source, i);
      continue;
    }
    if (isIdentStart(source[i] ?? '')) {
      const start = i;
      i++;
      while (i < n && isIdentPart(source[i] ?? '')) i++;
      const name = source.slice(start, i);
      if (!CALL_NAMES.has(name)) continue;
      const open = skipWs(source, i);
      if (source[open] !== '(') continue;
      const close = matchParen(source, open);
      const callText = source.slice(start, close);
      if (!isAllowed(source, start, open, close)) {
        snippets.push(callText.replace(/\s+/g, ' ').trim());
      }
      i = open + 1;
      continue;
    }
    i++;
  }
  return snippets;
}

function isAllowed(source: string, start: number, open: number, close: number): boolean {
  if (hasOwnRefetchNone(source, open, close)) return true;
  return lineAboveAllows(source, start);
}

function hasOwnRefetchNone(source: string, open: number, close: number): boolean {
  let paren = 0;
  let brace = 0;
  let i = open;
  while (i < close) {
    if (source.startsWith('//', i)) {
      const nl = source.indexOf('\n', i);
      i = nl === -1 || nl >= close ? close : nl + 1;
      continue;
    }
    if (source.startsWith('/*', i)) {
      const end = source.indexOf('*/', i + 2);
      i = end === -1 || end >= close ? close : end + 2;
      continue;
    }
    const quote = source[i];
    if (quote === "'" || quote === '"' || quote === '`') {
      i = Math.min(skipString(source, i), close);
      continue;
    }
    const ch = source[i];
    if (ch === '(') {
      paren++;
      i++;
      continue;
    }
    if (ch === ')') {
      paren--;
      i++;
      continue;
    }
    if (paren === 1 && ch === '{') {
      brace++;
      i++;
      continue;
    }
    if (paren === 1 && ch === '}') {
      brace--;
      i++;
      continue;
    }
    if (paren === 1 && brace === 1 && isIdentStart(ch ?? '')) {
      const identStart = i;
      i++;
      while (i < close && isIdentPart(source[i] ?? '')) i++;
      if (source.slice(identStart, i) !== 'refetchType') continue;
      const colon = skipWs(source, i);
      if (source[colon] !== ':') continue;
      const value = skipWs(source, colon + 1);
      if (readNoneLiteral(source, value) !== -1) return true;
      continue;
    }
    i++;
  }
  return false;
}

function readNoneLiteral(source: string, i: number): number {
  const quote = source[i];
  if (quote !== "'" && quote !== '"') return -1;
  if (source.slice(i + 1, i + 5) !== 'none') return -1;
  if (source[i + 5] !== quote) return -1;
  return i + 6;
}

function lineAboveAllows(source: string, index: number): boolean {
  let cursor = source.lastIndexOf('\n', index - 1);
  while (cursor > 0) {
    const prev = source.lastIndexOf('\n', cursor - 1);
    const line = source.slice(prev + 1, cursor).replace(/\r$/, '');
    if (line.trim() !== '') return line.includes('bandwidth-ok');
    cursor = prev;
  }
  return false;
}

function matchParen(source: string, open: number): number {
  let depth = 0;
  let i = open;
  while (i < source.length) {
    if (source.startsWith('//', i)) {
      const nl = source.indexOf('\n', i);
      i = nl === -1 ? source.length : nl + 1;
      continue;
    }
    if (source.startsWith('/*', i)) {
      const end = source.indexOf('*/', i + 2);
      i = end === -1 ? source.length : end + 2;
      continue;
    }
    const quote = source[i];
    if (quote === "'" || quote === '"' || quote === '`') {
      i = skipString(source, i);
      continue;
    }
    if (source[i] === '(') depth++;
    else if (source[i] === ')') {
      depth--;
      if (depth === 0) return i + 1;
    }
    i++;
  }
  return source.length;
}

function skipString(source: string, i: number): number {
  const quote = source[i];
  if (quote === '`') return skipTemplate(source, i + 1);
  i++;
  while (i < source.length) {
    if (source[i] === '\\') {
      i += 2;
      continue;
    }
    if (source[i] === quote) return i + 1;
    i++;
  }
  return i;
}

function skipTemplate(source: string, i: number): number {
  while (i < source.length) {
    if (source[i] === '\\') {
      i += 2;
      continue;
    }
    if (source[i] === '`') return i + 1;
    if (source[i] === '$' && source[i + 1] === '{') {
      i = matchBrace(source, i + 1);
      continue;
    }
    i++;
  }
  return i;
}

function matchBrace(source: string, open: number): number {
  let depth = 0;
  let i = open;
  while (i < source.length) {
    if (source.startsWith('//', i)) {
      const nl = source.indexOf('\n', i);
      i = nl === -1 ? source.length : nl + 1;
      continue;
    }
    if (source.startsWith('/*', i)) {
      const end = source.indexOf('*/', i + 2);
      i = end === -1 ? source.length : end + 2;
      continue;
    }
    const quote = source[i];
    if (quote === "'" || quote === '"' || quote === '`') {
      i = skipString(source, i);
      continue;
    }
    if (source[i] === '{') depth++;
    else if (source[i] === '}') {
      depth--;
      if (depth === 0) return i + 1;
    }
    i++;
  }
  return source.length;
}

function skipWs(source: string, i: number): number {
  while (i < source.length && /\s/.test(source[i] ?? '')) i++;
  return i;
}

function isIdentStart(ch: string): boolean {
  return /[A-Za-z_$]/.test(ch);
}

function isIdentPart(ch: string): boolean {
  return /[A-Za-z0-9_$]/.test(ch);
}

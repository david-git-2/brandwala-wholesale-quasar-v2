#!/usr/bin/env node
/**
 * WCAG 2.1 / 2.2 AA static accessibility gate for TradeFlow BD web app.
 * Checks:
 *  1. web/index.html sets <html lang="..."> and allows zoom (no user-scalable=no / maximum-scale=1).
 *  2. Icon-only <q-btn> and <TfBtn variant="icon"> controls declare an accessible name (aria-label / aria-labelledby).
 *  3. Error/negative/offline <q-banner> elements declare role="alert" or aria-live.
 */

import fs from 'node:fs';
import path from 'node:path';

const ROOT = process.cwd();
const WEB_SRC = path.join(ROOT, 'web', 'src');
const INDEX_HTML = path.join(ROOT, 'web', 'index.html');

const ERROR_BANNER_RE =
  /\b(bg-negative|bg-negative-soft|text-negative|bg-red(-\d+)?|text-red(-\d+)?|isError|errorMessage|errorMsg|loadError|saveError|submitError|fetchError|offline)\b|\bv-(?:else-)?if="[^"]*\berror\b[^"]*"/i;

function walkVueFiles(dir) {
  const results = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkVueFiles(full));
    } else if (entry.name.endsWith('.vue')) {
      results.push(full);
    }
  }
  return results;
}

function findTagEnd(src, startIdx) {
  let quote = null;
  for (let i = startIdx; i < src.length; i++) {
    const ch = src[i];
    if (quote) {
      if (ch === quote) quote = null;
    } else if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (ch === '>') {
      return i;
    }
  }
  return -1;
}

function lineNumberAt(src, index) {
  let line = 1;
  for (let i = 0; i < index; i++) {
    if (src.charCodeAt(i) === 10) line++;
  }
  return line;
}

const failures = [];

// 1. Check web/index.html
const indexHtml = fs.readFileSync(INDEX_HTML, 'utf8');
if (!/<html\b[^>]*\blang="[a-z]{2,}(?:-[A-Za-z0-9]+)?"/i.test(indexHtml)) {
  failures.push('web/index.html: <html> is missing a valid lang attribute (WCAG 3.1.1)');
}
const viewportMatch = indexHtml.match(/<meta\b[^>]*name="viewport"[^>]*>/i);
if (viewportMatch && /user-scalable\s*=\s*no|maximum-scale\s*=\s*1(?:\.0)?\b/i.test(viewportMatch[0])) {
  failures.push('web/index.html: viewport meta blocks pinch zoom (WCAG 1.4.4)');
}

// 2 & 3. Scan Vue files
const vueFiles = walkVueFiles(WEB_SRC);
let qBtnChecked = 0;
let tfIconBtnChecked = 0;
let errorBannerChecked = 0;

for (const file of vueFiles) {
  const rel = path.relative(ROOT, file);
  const src = fs.readFileSync(file, 'utf8');

  // Check <q-btn>
  let pos = 0;
  while (pos < src.length) {
    const idx = src.indexOf('<q-btn', pos);
    if (idx === -1) break;
    const nextChar = src[idx + 6];
    if (nextChar && !/[\s/>]/.test(nextChar)) {
      pos = idx + 6;
      continue;
    }
    const endIdx = findTagEnd(src, idx + 6);
    if (endIdx === -1) break;

    const openTag = src.slice(idx, endIdx + 1);
    const isSelf = openTag.endsWith('/>');
    const attrs = openTag.slice(6, isSelf ? -2 : -1);

    let body = '';
    if (!isSelf) {
      const closeIdx = src.indexOf('</q-btn>', endIdx + 1);
      if (closeIdx !== -1) body = src.slice(endIdx + 1, closeIdx);
    }

    const strippedBody = body
      .replace(/<q-tooltip[\s\S]*?<\/q-tooltip>/g, '')
      .replace(/<q-menu[\s\S]*?<\/q-menu>/g, '')
      .replace(/<q-badge[\s\S]*?<\/q-badge>/g, '')
      .replace(/<!--[\s\S]*?-->/g, '')
      .trim();

    const hasIcon = /(?:^|\s):?icon=/.test(attrs);
    const hasLabel = /(?:^|\s):?label=/.test(attrs);
    const hasAria = /(?:^|\s):?aria-label=|(?:^|\s):?aria-labelledby=/.test(attrs);
    const isIconNone = /(?:^|\s)icon="none"/.test(attrs);

    if (hasIcon && !hasLabel && !isIconNone && strippedBody === '') {
      qBtnChecked++;
      if (!hasAria) {
        failures.push(`${rel}:${lineNumberAt(src, idx)}: icon-only <q-btn> missing aria-label`);
      }
    }
    pos = endIdx + 1;
  }

  // Check <TfBtn variant="icon">
  pos = 0;
  while (pos < src.length) {
    const idx = src.indexOf('<TfBtn', pos);
    if (idx === -1) break;
    const nextChar = src[idx + 6];
    if (nextChar && !/[\s/>]/.test(nextChar)) {
      pos = idx + 6;
      continue;
    }
    const endIdx = findTagEnd(src, idx + 6);
    if (endIdx === -1) break;

    const openTag = src.slice(idx, endIdx + 1);
    const isSelf = openTag.endsWith('/>');
    const attrs = openTag.slice(6, isSelf ? -2 : -1);

    if (/\bvariant="icon"/.test(attrs)) {
      tfIconBtnChecked++;
      if (!/\b:?aria-label=|\b:?aria-labelledby=/.test(attrs)) {
        failures.push(`${rel}:${lineNumberAt(src, idx)}: <TfBtn variant="icon"> missing aria-label`);
      }
    }
    pos = endIdx + 1;
  }

  // Check error <q-banner>
  pos = 0;
  while (pos < src.length) {
    const idx = src.indexOf('<q-banner', pos);
    if (idx === -1) break;
    const nextChar = src[idx + 9];
    if (nextChar && !/[\s/>]/.test(nextChar)) {
      pos = idx + 9;
      continue;
    }
    const endIdx = findTagEnd(src, idx + 9);
    if (endIdx === -1) break;

    const openTag = src.slice(idx, endIdx + 1);
    const isSelf = openTag.endsWith('/>');
    const attrs = openTag.slice(9, isSelf ? -2 : -1);

    if (ERROR_BANNER_RE.test(attrs)) {
      errorBannerChecked++;
      if (!/\b:?role=|\b:?aria-live=/.test(attrs)) {
        failures.push(`${rel}:${lineNumberAt(src, idx)}: error <q-banner> missing role="alert" or aria-live`);
      }
    }
    pos = endIdx + 1;
  }
}

console.log(
  `TradeFlow BD — WCAG a11y gate (${vueFiles.length} Vue files, ${qBtnChecked} icon <q-btn>, ${tfIconBtnChecked} icon <TfBtn>, ${errorBannerChecked} error <q-banner>)`,
);

if (failures.length) {
  console.error(`\nAccessibility check FAILED (${failures.length} issue(s)):`);
  for (const f of failures.slice(0, 50)) console.error(`  - ${f}`);
  if (failures.length > 50) console.error(`  ... and ${failures.length - 50} more`);
  process.exit(1);
}

console.log('Accessibility check PASSED — 0 violations');

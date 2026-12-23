#!/usr/bin/env node
/**
 * Combined UI / Theme / Budget check runner (`pnpm ui:test`).
 * Runs contrast, UI color/button lint, and perf-budget checks with concise output.
 */

import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');

function runScript(scriptPath) {
  const res = spawnSync(process.execPath, [scriptPath], {
    cwd: rootDir,
    encoding: 'utf8',
    env: process.env,
  });
  return {
    status: res.status ?? 1,
    stdout: res.stdout || '',
    stderr: res.stderr || '',
  };
}

function summarizeContrast(res) {
  const lines = res.stdout.split('\n');
  const pairRows = lines.filter((l) => /^(light|dark)\s+\|/.test(l));
  const passed = pairRows.filter((l) => /\|\s+PASS/.test(l)).length;
  const total = pairRows.length;

  if (res.status === 0) {
    return {
      ok: true,
      label: 'PASS',
      summary: `${passed}/${total} color pairs meet WCAG minimums`,
      details: [],
    };
  }

  const failLines = res.stderr
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l.startsWith('- '));
  return {
    ok: false,
    label: 'FAIL',
    summary: `${total - passed}/${total} color pair(s) failed`,
    details: failLines,
  };
}

function summarizeUiColors(res) {
  const totalMatch = res.stdout.match(/Total violations:\s*(\d+)/);
  const total = totalMatch ? Number(totalMatch[1]) : 0;

  const extractRule = (rule) => {
    const m = res.stdout.match(new RegExp(`'${rule}':\\s*(\\d+)`));
    return m ? Number(m[1]) : 0;
  };

  const noCaps = extractRule('q-btn-missing-no-caps');
  const hex = extractRule('hardcoded-hex');
  const palette = extractRule('raw-quasar-palette');
  const glossy = extractRule('q-btn-push-glossy');

  const parts = [];
  if (noCaps) parts.push(`${noCaps} missing no-caps`);
  if (hex) parts.push(`${hex} hardcoded hex`);
  if (palette) parts.push(`${palette} raw palette`);
  if (glossy) parts.push(`${glossy} push/glossy`);

  const ok = res.status === 0;
  if (total === 0 && ok) {
    return { ok: true, label: 'PASS', summary: '0 violations', details: [] };
  }

  return {
    ok,
    label: ok ? 'WARN' : 'FAIL',
    summary: `${total} advisory (${parts.join(', ')}) — run \`pnpm check:ui-colors\` for list`,
    details: [],
  };
}

function summarizePerfBudget(res) {
  const clean = (s) => s.replace(/\x1b\[[0-9;]*m/g, '');
  const out = clean(res.stdout);
  const err = clean(res.stderr);

  const getNum = (label) => {
    const m = out.match(new RegExp(`${label}:\\s*(\\d+)`));
    return m ? Number(m[1]) : 0;
  };

  const allowed = getNum('Allowed \\(allowlisted\\) usages');
  const warnings = getNum('Warnings \\(non-standard\\)');
  const violations = getNum('Violations \\(blocked\\)');

  if (res.status === 0) {
    return {
      ok: true,
      label: 'PASS',
      summary: `0 violations (${warnings} warning(s), ${allowed} allowlisted)`,
      details: [],
    };
  }

  const violationLines = err
    .split('\n')
    .map((l) => l.trim())
    .filter((l) => l.startsWith('[VIOLATION]'))
    .map((l) => `- ${l.replace('[VIOLATION] ', '')}`);

  return {
    ok: false,
    label: 'FAIL',
    summary: `${violations} violation(s), ${warnings} warning(s), ${allowed} allowlisted`,
    details: violationLines,
  };
}

const checks = [
  { name: 'Contrast   ', res: summarizeContrast(runScript('scripts/check-contrast.mjs')) },
  { name: 'UI Colors  ', res: summarizeUiColors(runScript('scripts/check-ui-colors.mjs')) },
  { name: 'Perf Budget', res: summarizePerfBudget(runScript('web/scripts/perf-budget.mjs')) },
];

console.log('UI / Theme / Budget Checks\n');
for (const { name, res } of checks) {
  console.log(`  [${res.label}] ${name} — ${res.summary}`);
  for (const d of res.details) {
    console.log(`           ${d}`);
  }
}

const failedCount = checks.filter((c) => !c.res.ok).length;
console.log('');
if (failedCount > 0) {
  console.error(`Result: FAILED (${failedCount} check(s) failed)`);
  process.exit(1);
}

console.log('Result: PASSED');

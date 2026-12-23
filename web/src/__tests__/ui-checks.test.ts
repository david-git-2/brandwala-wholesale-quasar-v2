import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';

const repoRoot = path.resolve(import.meta.dirname, '../../..');
const contrastScript = path.join(repoRoot, 'scripts/check-contrast.mjs');
const perfBudgetScript = path.join(repoRoot, 'web/scripts/perf-budget.mjs');

const tempPaths: string[] = [];

function makeTempDir(prefix: string): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
  tempPaths.push(dir);
  return dir;
}

afterEach(() => {
  while (tempPaths.length > 0) {
    const target = tempPaths.pop();
    if (target) fs.rmSync(target, { recursive: true, force: true });
  }
});

describe('check-contrast.mjs', () => {
  it('passes for current light and dark tokens', () => {
    const res = spawnSync(process.execPath, [contrastScript], {
      cwd: repoRoot,
      encoding: 'utf8',
    });

    expect(res.status).toBe(0);
    expect(res.stdout).toContain('Contrast check PASSED');
  });

  it('exits 1 when a UI pair is under 3:1', () => {
    const tmpDir = makeTempDir('contrast-ui-fail-');
    const tmpScript = path.join(tmpDir, 'check-contrast.mjs');
    const source = fs.readFileSync(contrastScript, 'utf8');
    fs.writeFileSync(tmpScript, source.replace("disabledInk: '#748399'", "disabledInk: '#94a3b8'"));

    const res = spawnSync(process.execPath, [tmpScript], {
      cwd: repoRoot,
      encoding: 'utf8',
    });

    expect(res.status).toBe(1);
    expect(res.stdout).toContain('FAIL (UI)');
    expect(res.stderr).toContain('disabled-ink on disabled-bg (UI)');
  });

  it('exits 1 when a text pair is under 4.5:1', () => {
    const tmpDir = makeTempDir('contrast-text-fail-');
    const tmpScript = path.join(tmpDir, 'check-contrast.mjs');
    const source = fs.readFileSync(contrastScript, 'utf8');
    fs.writeFileSync(tmpScript, source.replace("muted: '#475569'", "muted: '#94a3b8'"));

    const res = spawnSync(process.execPath, [tmpScript], {
      cwd: repoRoot,
      encoding: 'utf8',
    });

    expect(res.status).toBe(1);
    expect(res.stderr).toContain('light/muted on surface');
  });
});

describe('perf-budget.mjs', () => {
  it('passes for current web/src with allowlisted blur', () => {
    const res = spawnSync(process.execPath, [perfBudgetScript], {
      cwd: path.join(repoRoot, 'web'),
      encoding: 'utf8',
    });

    expect(res.status).toBe(0);
    expect(res.stdout).toContain('SUCCESS: Performance budget checks passed');
  });

  it('passes when backdrop-filter is only in allowlisted files or selectors', () => {
    const tmpSrc = makeTempDir('perf-budget-allow-');
    fs.writeFileSync(
      path.join(tmpSrc, 'ImageLightbox.vue'),
      '<style>.lightbox-overlay { backdrop-filter: blur(8px); }</style>\n',
    );
    fs.writeFileSync(
      path.join(tmpSrc, 'PageInitialLoader.vue'),
      '<style>.loader { backdrop-filter: blur(2px); }</style>\n',
    );
    fs.writeFileSync(
      path.join(tmpSrc, 'Shell.vue'),
      '<style>.signout-dialog :deep(.q-dialog__backdrop) { backdrop-filter: blur(8px); }</style>\n',
    );

    const res = spawnSync(process.execPath, [perfBudgetScript], {
      cwd: path.join(repoRoot, 'web'),
      encoding: 'utf8',
      env: { ...process.env, PERF_BUDGET_SRC_DIR: tmpSrc },
    });

    expect(res.status).toBe(0);
    expect(res.stdout).toContain('Allowed (allowlisted) usages:      3');
    expect(res.stdout).toContain('Violations (blocked):              0');
  });

  it('exits 1 when a new backdrop-filter is outside the allowlist', () => {
    const tmpSrc = makeTempDir('perf-budget-fail-');
    fs.writeFileSync(
      path.join(tmpSrc, 'CustomCard.vue'),
      '<style>.custom-card { backdrop-filter: blur(6px); }</style>\n',
    );

    const res = spawnSync(process.execPath, [perfBudgetScript], {
      cwd: path.join(repoRoot, 'web'),
      encoding: 'utf8',
      env: { ...process.env, PERF_BUDGET_SRC_DIR: tmpSrc },
    });

    expect(res.status).toBe(1);
    expect(res.stderr).toContain('[VIOLATION]');
    expect(res.stderr).toContain('CustomCard.vue:1');
  });
});

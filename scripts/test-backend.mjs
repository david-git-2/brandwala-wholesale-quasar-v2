#!/usr/bin/env node
import { spawnSync } from 'node:child_process';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const testsDir = path.join(root, 'supabase', 'tests');
const containerName = process.env.SUPABASE_DB_CONTAINER || 'supabase_db_brandwala-wholesale-quasar';

const args = process.argv.slice(2);
const verbose = args.includes('--verbose') || args.includes('-v');
const ppOnly = args.includes('--pp');

let moduleName = null;
const explicitFiles = [];
for (let i = 0; i < args.length; i += 1) {
  const a = args[i];
  if (a === '--verbose' || a === '-v' || a === '--pp') continue;
  if (a === '--module' && args[i + 1]) {
    moduleName = args[i + 1].toLowerCase();
    i += 1;
  } else if (a.startsWith('--module=')) {
    moduleName = a.slice('--module='.length).toLowerCase();
  } else if (!a.startsWith('-')) {
    explicitFiles.push(a);
  }
}

const MODULE_MATCHERS = {
  proxy_purchase: (f) => f === '000_money_kernel_bootstrap.sql' || f.startsWith('pp_'),
  pp: (f) => f === '000_money_kernel_bootstrap.sql' || f.startsWith('pp_'),
  shipment: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f === '001_cross_module_golden_helpers.sql' ||
    f.startsWith('002_shipment_') ||
    f.startsWith('post_shipment_') ||
    f.startsWith('shipment_'),
  bills_pays: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('bills_') ||
    f.startsWith('golden_bills_pays_') ||
    f.startsWith('tier1_bills_pays_') ||
    f === 'desk_kernel_bridge.sql',
  money: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    /^money_kernel_/.test(f),
  dropship: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('golden_dropship_') ||
    f.startsWith('dropship_'),
  stock: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('stock_') ||
    f.startsWith('wms_') ||
    f.startsWith('receiving_') ||
    f === 'global_stock_sku_search.sql' ||
    f === 'manual_warehouse_draft_hold_stock.sql' ||
    f === 'product_catalog.sql',
  core: (f) =>
    f === 'document_numbering.sql' ||
    f === 'no_parent_tenant_id.sql' ||
    f === 'golden_profile_activity_two_sided.sql' ||
    f === 'tags_and_push_subscriptions.sql',
  reporting: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('reporting_') ||
    f.startsWith('customer_report_'),
  shop: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('shop_'),
  costing: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('costing_') ||
    f.startsWith('pbc_') ||
    f === 'order_pbc_shipment_weight_prefill.sql',
  auth: (f) =>
    f.startsWith('auth_') ||
    f.startsWith('b1_multi_tenant_rls_') ||
    f === 'membership_list_and_owner_email.sql',
  tasks: (f) =>
    f.startsWith('tasks_') ||
    f.startsWith('b7_tasks_'),
  tenant: (f) =>
    f.startsWith('tenant_') ||
    f === 'no_parent_tenant_id.sql',
  people: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('customer_account_') ||
    f.startsWith('customer_group_') ||
    f.startsWith('vendor_') ||
    f === 'golden_profile_activity_two_sided.sql',
  investor: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f.startsWith('investor_'),
  standards: (f) =>
    f === '000_money_kernel_bootstrap.sql' ||
    f === 'asvs_l2_compliance.sql' ||
    f === 'ias21_fx_compliance.sql' ||
    f === 'iso4217_currency_compliance.sql' ||
    f === 'itu_e164_phone_compliance.sql' ||
    f === 'rpc_problem_details_contract.sql',
};

const useColor = process.stdout.isTTY && !process.env.NO_COLOR;
const c = {
  reset: useColor ? '\x1b[0m' : '',
  bold: useColor ? '\x1b[1m' : '',
  dim: useColor ? '\x1b[2m' : '',
  green: useColor ? '\x1b[32m' : '',
  red: useColor ? '\x1b[31m' : '',
  yellow: useColor ? '\x1b[33m' : '',
  cyan: useColor ? '\x1b[36m' : '',
};

function resolveTestFiles() {
  if (explicitFiles.length > 0) {
    return explicitFiles.map((f) => (path.isAbsolute(f) ? f : path.resolve(root, f)));
  }
  const all = readdirSync(testsDir)
    .filter((f) => f.endsWith('.sql'))
    .sort();
  if (ppOnly) {
    return all.filter((f) => f.startsWith('pp_')).map((f) => path.join(testsDir, f));
  }
  if (moduleName) {
    const matcher = MODULE_MATCHERS[moduleName];
    if (!matcher) {
      const valid = [...Object.keys(MODULE_MATCHERS).filter((k) => k !== 'pp'), 'functions'].join(', ');
      console.error(`${c.red}Unknown --module "${moduleName}". Valid modules: ${valid}${c.reset}`);
      process.exit(1);
    }
    return all.filter(matcher).map((f) => path.join(testsDir, f));
  }
  return all.map((f) => path.join(testsDir, f));
}

function parseTap(stdout) {
  const lines = stdout.split(/\r?\n/);
  let planned = null;
  const cases = [];
  const diagnostics = [];

  for (const raw of lines) {
    const line = raw.trimEnd();
    if (!line) continue;

    const planMatch = line.match(/^1\.\.(\d+)$/);
    if (planMatch) {
      planned = Number(planMatch[1]);
      continue;
    }

    const okMatch = line.match(/^(ok|not ok)\s+(\d+)(?:\s+-\s+(.*))?$/);
    if (okMatch) {
      cases.push({
        passed: okMatch[1] === 'ok',
        num: Number(okMatch[2]),
        name: (okMatch[3] || `test ${okMatch[2]}`).trim(),
      });
      continue;
    }

    if (line.startsWith('#')) {
      diagnostics.push(line.replace(/^#\s?/, ''));
    }
  }

  return { planned, cases, diagnostics };
}

function psqlExec(sql) {
  return spawnSync(
    'docker',
    [
      'exec',
      '-i',
      containerName,
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-X',
      '-q',
      '-t',
      '-A',
      '-v',
      'ON_ERROR_STOP=1',
      '-P',
      'pager=off',
    ],
    { cwd: root, input: sql, encoding: 'utf8' },
  );
}

function runSqlFile(filePath) {
  const sql = readFileSync(filePath, 'utf8');
  const start = performance.now();
  const res = psqlExec(sql);
  const durationMs = Math.round(performance.now() - start);
  const tap = parseTap(res.stdout || '');
  const passedCount = tap.cases.filter((t) => t.passed).length;
  const failedCount = tap.cases.filter((t) => !t.passed).length;
  const totalCount = tap.planned ?? tap.cases.length;
  const ok = res.status === 0 && failedCount === 0 && (tap.planned == null || passedCount === tap.planned);

  return {
    name: path.basename(filePath),
    ok,
    durationMs,
    passedCount,
    failedCount,
    totalCount,
    cases: tap.cases,
    diagnostics: tap.diagnostics,
    stderr: (res.stderr || '').trim(),
  };
}

function runFunctionTests() {
  console.log(`\n${c.bold}${c.cyan}Running Supabase Edge Function (Deno) tests...${c.reset}\n`);
  const res = spawnSync(
    'deno',
    ['test', '--allow-env', '--no-check', 'supabase/functions'],
    { cwd: root, stdio: 'inherit' },
  );
  if (res.error) {
    console.error(`${c.red}Failed to run deno test:${c.reset} ${res.error.message}`);
    return false;
  }
  return res.status === 0;
}

const isFullRun = !moduleName && !ppOnly && explicitFiles.length === 0;

if (moduleName === 'functions') {
  const ok = runFunctionTests();
  process.exit(ok ? 0 : 1);
}

const files = resolveTestFiles();
if (files.length === 0) {
  console.error(`${c.red}No SQL test files found.${c.reset}`);
  process.exit(1);
}

const hadPgtapRes = psqlExec("SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pgtap');");
const hadPgtap = (hadPgtapRes.stdout || '').trim() === 't';
if (!hadPgtap) {
  const extRes = psqlExec('CREATE EXTENSION IF NOT EXISTS pgtap;');
  if (extRes.status !== 0) {
    console.error(`${c.red}Failed to enable pgtap extension:${c.reset}\n${extRes.stderr}`);
    process.exit(1);
  }
}

console.log(`${c.bold}${c.cyan}Running ${files.length} pgTAP test file(s)...${c.reset}\n`);

let filesPassed = 0;
let filesFailed = 0;
let testsPassed = 0;
let testsFailed = 0;
const suiteStart = performance.now();

try {
  for (const file of files) {
    const r = runSqlFile(file);
    testsPassed += r.passedCount;
    testsFailed += r.failedCount;

    if (r.ok) {
      filesPassed += 1;
      console.log(
        ` ${c.green}✓${c.reset} ${c.bold}${r.name}${c.reset} ${c.dim}(${r.passedCount}/${r.totalCount}) ${r.durationMs}ms${c.reset}`,
      );
      if (verbose) {
        for (const tc of r.cases) {
          console.log(`   ${c.green}✓${c.reset} ${c.dim}${tc.name}${c.reset}`);
        }
      }
    } else {
      filesFailed += 1;
      console.log(
        ` ${c.red}✗${c.reset} ${c.bold}${r.name}${c.reset} ${c.red}(${r.passedCount}/${r.totalCount})${c.reset} ${c.dim}${r.durationMs}ms${c.reset}`,
      );
      for (const tc of r.cases) {
        if (!tc.passed) {
          console.log(`   ${c.red}✗${c.reset} ${tc.name}`);
        }
      }
      for (const diag of r.diagnostics) {
        console.log(`   ${c.yellow}${diag}${c.reset}`);
      }
      if (r.stderr) {
        for (const line of r.stderr.split(/\r?\n/).slice(0, 10)) {
          console.log(`   ${c.red}${line}${c.reset}`);
        }
      }
    }
  }
} finally {
  if (!hadPgtap) {
    psqlExec('DROP EXTENSION IF EXISTS pgtap;');
  }
}

const totalMs = Math.round(performance.now() - suiteStart);
console.log('');
console.log(
  ` ${c.bold}Test Files${c.reset}  ${filesFailed ? `${c.red}${filesFailed} failed${c.reset} | ` : ''}${c.green}${filesPassed} passed${c.reset} ${c.dim}(${files.length})${c.reset}`,
);
console.log(
  `      ${c.bold}Tests${c.reset}  ${testsFailed ? `${c.red}${testsFailed} failed${c.reset} | ` : ''}${c.green}${testsPassed} passed${c.reset} ${c.dim}(${testsPassed + testsFailed})${c.reset}`,
);
console.log(`   ${c.bold}Duration${c.reset}  ${totalMs}ms`);

const functionsOk = isFullRun ? runFunctionTests() : true;

if (filesFailed > 0 || !functionsOk) {
  process.exit(1);
}

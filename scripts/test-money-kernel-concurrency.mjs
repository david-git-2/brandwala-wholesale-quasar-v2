#!/usr/bin/env node
/**
 * Suite 10: Multi-Session Concurrency & Contention (MK-CONC-01..10)
 * Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 10).
 *
 * Runs parallel independent `psql` sessions inside the local Supabase DB container
 * outside a single rollback transaction, synchronized via a clock_timestamp() barrier.
 */
import { spawn } from 'node:child_process';

const CONTAINER = process.env.SUPABASE_DB_CONTAINER || 'supabase_db_brandwala-wholesale-quasar';
const ITERATIONS = Number(process.env.MK_CONC_ITERS || 10);

function runPsql(sql) {
  return new Promise((resolve) => {
    const child = spawn(
      'docker',
      ['exec', '-i', CONTAINER, 'psql', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-X', '-qAt'],
      { stdio: ['pipe', 'pipe', 'pipe'] },
    );
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d) => {
      stdout += d.toString();
    });
    child.stderr.on('data', (d) => {
      stderr += d.toString();
    });
    child.on('close', (code) => {
      resolve({ ok: code === 0, code, stdout: stdout.trim(), stderr: stderr.trim() });
    });
    child.stdin.write(sql);
    child.stdin.end();
  });
}

async function runBarrierSessions(tenantId, bodies, barrierDelayMs = 250) {
  const targetEpochSec = (Date.now() + barrierDelayMs) / 1000;
  return Promise.all(
    bodies.map((body) =>
      runPsql(`
        BEGIN;
        SET LOCAL statement_timeout = '10s';
        SELECT public._test_pgtap_auth();
        SELECT public._test_set_workspace_tenant(${tenantId});
        SELECT pg_sleep(GREATEST(0, EXTRACT(EPOCH FROM (to_timestamp(${targetEpochSec}) - clock_timestamp()))));
        ${body}
        COMMIT;
      `),
    ),
  );
}

function assertNoDeadlock(results, label) {
  for (const r of results) {
    if (!r.ok && (r.stderr.includes('40P01') || /deadlock detected/i.test(r.stderr))) {
      throw new Error(`${label}: deadlock detected (40P01): ${r.stderr}`);
    }
  }
}

async function setupFixture() {
  const res = await runPsql(`
    SELECT public._test_money_kernel_bootstrap()::text;
  `);
  if (!res.ok) throw new Error(`bootstrap failed: ${res.stderr}`);
  const ctx = JSON.parse(res.stdout.split('\n').pop());
  const tenantId = ctx.tenant_id;
  const custId = ctx.customer_profile_id;
  const tenId = ctx.tenant_profile_id;

  const extra = await runPsql(`
    SELECT public._test_pgtap_auth();
    SELECT public._test_set_workspace_tenant(${tenantId});
    SELECT jsonb_build_object(
      'l1', public.fn_provision_kernel_cashbook_currency(${tenantId}, ${custId}, 'BDT', 'main', 1),
      'l2', public.fn_provision_kernel_cashbook_currency(${tenantId}, ${tenId}, 'BDT', 'main', 1),
      'l3', public.fn_provision_kernel_cashbook_currency(${tenantId}, ${custId}, 'BDT', 'courier_bdt', 1)
    )::text;
  `);
  if (!extra.ok) throw new Error(`provision failed: ${extra.stderr}`);
  const lots = JSON.parse(extra.stdout.split('\n').pop());

  // Ensure l1 < l2 (they are created sequentially so l1 < l2)
  return { tenantId, custId, tenId, ...lots };
}

async function createIssuedBill(tenantId, fromProf, toProf, amount) {
  const res = await runPsql(`
    BEGIN;
    SELECT public._test_pgtap_auth();
    SELECT public._test_set_workspace_tenant(${tenantId});
    SELECT (public.rpc_create_bill(jsonb_build_object(
      'tenant_id', ${tenantId},
      'kind', 'sales_invoice_wholesale',
      'from_profile_id', ${fromProf},
      'to_profile_id', ${toProf},
      'counterparty_profile_id', ${fromProf},
      'currency_code', 'BDT',
      'auto_issue', true,
      'lines', jsonb_build_array(
        jsonb_build_object('item_kind', 'charge', 'description', 'conc', 'quantity', 1, 'unit_price', ${amount})
      )
    )) ->> 'bill_id')::bigint;
    COMMIT;
  `);
  if (!res.ok) throw new Error(`createIssuedBill failed: ${res.stderr}`);
  return Number(res.stdout.split('\n').pop());
}

async function deposit(tenantId, profId, potId, amount) {
  const res = await runPsql(`
    BEGIN;
    SELECT public._test_pgtap_auth();
    SELECT public._test_set_workspace_tenant(${tenantId});
    SELECT (public.rpc_deposit(${tenantId}, ${profId}, ${amount}, 'BDT', ${potId}) ->> 'pays_id')::bigint;
    COMMIT;
  `);
  if (!res.ok) throw new Error(`deposit failed: ${res.stderr}`);
  return Number(res.stdout.split('\n').pop());
}

async function getBundleState(bundleId) {
  const res = await runPsql(`
    SELECT jsonb_build_object('amount', amount, 'closed_at', closed_at)::text
      FROM money_kernel.cash_bundles WHERE id = ${bundleId};
  `);
  if (!res.ok) throw new Error(`getBundleState failed: ${res.stderr}`);
  return JSON.parse(res.stdout.split('\n').pop());
}

async function getBillDue(billId) {
  const res = await runPsql(`
    SELECT due_amount::text FROM money_kernel.bills WHERE id = ${billId};
  `);
  if (!res.ok) throw new Error(`getBillDue failed: ${res.stderr}`);
  return Number(res.stdout.split('\n').pop());
}

async function cleanupFixture(tenantId) {
  await runPsql(`
    BEGIN;
    SET LOCAL money.allow_kernel_delete = '1';
    DELETE FROM money_kernel.bill_bundle_items WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.bill_bundles WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.bill_events WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.bill_settlements WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.bill_lines WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.bills WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.money_outbox WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.pay_bundle_lines WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.pays WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.invoice_no_counters WHERE tenant_id = ${tenantId};
    UPDATE money_kernel.cashbooks SET default_cash_bundle_id = NULL WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.cash_bundles WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.cash_locations WHERE tenant_id = ${tenantId};
    DELETE FROM money_kernel.cashbooks WHERE tenant_id = ${tenantId};
    DELETE FROM public.profiles WHERE tenant_id = ${tenantId};
    DELETE FROM public.memberships WHERE tenant_id = ${tenantId};
    ALTER TABLE public.tenants DISABLE TRIGGER USER;
    DELETE FROM public.tenants WHERE id = ${tenantId};
    ALTER TABLE public.tenants ENABLE TRIGGER USER;
    COMMIT;
  `);
}

// ---------------------------------------------------------------------------
// Test cases MK-CONC-01 .. MK-CONC-10
// ---------------------------------------------------------------------------

async function testConc01(fx) {
  // MK-CONC-01: Opposing rpc_pay_bills (L1->L2 on B_12 vs L2->L1 on B_21)
  for (let i = 0; i < ITERATIONS; i++) {
    await deposit(fx.tenantId, fx.custId, fx.l1, 10);
    await deposit(fx.tenantId, fx.tenId, fx.l2, 10);
    const b12 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 10);
    const b21 = await createIssuedBill(fx.tenantId, fx.tenId, fx.custId, 10);
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_pay_bills(${fx.tenantId}, ${fx.custId}, ${fx.l1}, 10, jsonb_build_array(jsonb_build_object('bill_id', ${b12}, 'amount', 10)), ${fx.l2});`,
      `SELECT public.rpc_pay_bills(${fx.tenantId}, ${fx.tenId}, ${fx.l2}, 10, jsonb_build_array(jsonb_build_object('bill_id', ${b21}, 'amount', 10)), ${fx.l1});`,
    ]);
    assertNoDeadlock(results, `MK-CONC-01 iter ${i}`);
    if (!results[0].ok || !results[1].ok) {
      throw new Error(`MK-CONC-01 iter ${i} failed: S1=${results[0].stderr} | S2=${results[1].stderr}`);
    }
  }
}

async function testConc02(fx) {
  // MK-CONC-02: Multi-lot p_bundle_debits opposite order ([{L1,50},{L3,50}] vs [{L3,50},{L1,50}])
  for (let i = 0; i < ITERATIONS; i++) {
    await deposit(fx.tenantId, fx.custId, fx.l1, 100);
    await deposit(fx.tenantId, fx.custId, fx.l3, 100);
    const b1 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 100);
    const b2 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 100);
    const d1 = JSON.stringify([{ cash_bundle_id: fx.l1, amount: 50 }, { cash_bundle_id: fx.l3, amount: 50 }]);
    const d2 = JSON.stringify([{ cash_bundle_id: fx.l3, amount: 50 }, { cash_bundle_id: fx.l1, amount: 50 }]);
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_pay_bills(${fx.tenantId}, ${fx.custId}, ${fx.l1}, 100, jsonb_build_array(jsonb_build_object('bill_id', ${b1}, 'amount', 100)), ${fx.l2}, '${d1}'::jsonb);`,
      `SELECT public.rpc_pay_bills(${fx.tenantId}, ${fx.custId}, ${fx.l3}, 100, jsonb_build_array(jsonb_build_object('bill_id', ${b2}, 'amount', 100)), ${fx.l2}, '${d2}'::jsonb);`,
    ]);
    assertNoDeadlock(results, `MK-CONC-02 iter ${i}`);
    if (!results[0].ok || !results[1].ok) {
      throw new Error(`MK-CONC-02 iter ${i} failed: S1=${results[0].stderr} | S2=${results[1].stderr}`);
    }
  }
}

async function testConc03(fx) {
  // MK-CONC-03: rpc_void_pays vs rpc_revert_pays on same transfer P1
  for (let i = 0; i < ITERATIONS; i++) {
    await deposit(fx.tenantId, fx.custId, fx.l1, 50);
    const tr = await runPsql(`
      BEGIN;
      SELECT public._test_pgtap_auth();
      SELECT public._test_set_workspace_tenant(${fx.tenantId});
      SELECT (public.rpc_transfer_same_profile(${fx.tenantId}, ${fx.l1}, ${fx.l3}, 50) ->> 'pays_id')::bigint;
      COMMIT;
    `);
    if (!tr.ok) throw new Error(`MK-CONC-03 setup transfer failed: ${tr.stderr}`);
    const p1 = Number(tr.stdout.split('\n').pop());
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_void_pays(${fx.tenantId}, ${p1}, 'conc void');`,
      `SELECT public.rpc_revert_pays(${fx.tenantId}, ${p1}, 'conc revert');`,
    ]);
    assertNoDeadlock(results, `MK-CONC-03 iter ${i}`);
    const successes = results.filter((r) => r.ok).length;
    const failures = results.filter((r) => !r.ok);
    if (successes !== 1 || failures.length !== 1) {
      throw new Error(`MK-CONC-03 iter ${i}: expected 1 success & 1 failure, got ${successes} ok`);
    }
    if (!failures[0].stderr.includes('invalid_state')) {
      throw new Error(`MK-CONC-03 iter ${i}: expected invalid_state, got ${failures[0].stderr}`);
    }
  }
}

async function testConc04(fx) {
  // MK-CONC-04: Double-spend race on cash_bundles (withdraw 80 + pay 80 on balance 100)
  for (let i = 0; i < ITERATIONS; i++) {
    // Drain l1 to 0 then deposit 100
    const st0 = await getBundleState(fx.l1);
    if (Number(st0.amount) > 0) {
      await runPsql(`
        BEGIN;
        SELECT public._test_pgtap_auth();
        SELECT public._test_set_workspace_tenant(${fx.tenantId});
        SELECT public.rpc_withdraw(${fx.tenantId}, ${fx.custId}, ${Number(st0.amount)}, 'BDT', ${fx.l1});
        COMMIT;
      `);
    }
    await deposit(fx.tenantId, fx.custId, fx.l1, 100);
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_withdraw(${fx.tenantId}, ${fx.custId}, 80, 'BDT', ${fx.l1});`,
      `SELECT public.rpc_withdraw(${fx.tenantId}, ${fx.custId}, 80, 'BDT', ${fx.l1});`,
    ]);
    assertNoDeadlock(results, `MK-CONC-04 withdraw iter ${i}`);
    const successes = results.filter((r) => r.ok).length;
    const failures = results.filter((r) => !r.ok);
    if (successes !== 1 || !failures[0].stderr.includes('insufficient_balance')) {
      throw new Error(`MK-CONC-04 iter ${i}: expected 1 ok + insufficient_balance, got ok=${successes}, err=${failures[0]?.stderr}`);
    }
    const st1 = await getBundleState(fx.l1);
    if (Number(st1.amount) !== 20) {
      throw new Error(`MK-CONC-04 iter ${i}: expected l1=20, got ${st1.amount}`);
    }
  }
}

async function testConc05(fx) {
  // MK-CONC-05: Double-pay race on bills (B1.due = 100, S1 & S2 pay 80 from distinct lots)
  for (let i = 0; i < ITERATIONS; i++) {
    await deposit(fx.tenantId, fx.custId, fx.l1, 80);
    await deposit(fx.tenantId, fx.custId, fx.l3, 80);
    const b1 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 100);
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_pay_bill(${fx.tenantId}, ${b1}, ${fx.custId}, ${fx.l1}, 80, ${fx.l2});`,
      `SELECT public.rpc_pay_bill(${fx.tenantId}, ${b1}, ${fx.custId}, ${fx.l3}, 80, ${fx.l2});`,
    ]);
    assertNoDeadlock(results, `MK-CONC-05 iter ${i}`);
    const successes = results.filter((r) => r.ok).length;
    if (successes !== 1) {
      throw new Error(`MK-CONC-05 iter ${i}: expected 1 ok, got ${successes} (${results.map((r) => r.stderr).join(' | ')})`);
    }
    const due = await getBillDue(b1);
    if (due !== 20) {
      throw new Error(`MK-CONC-05 iter ${i}: expected due=20, got ${due}`);
    }
  }
}

async function testConc06(fx) {
  // MK-CONC-06: Concurrent idempotency_key race (identical vs mutated)
  for (let i = 0; i < ITERATIONS; i++) {
    const keySame = `conc-idem-same-${i}-${Date.now()}`;
    const resSame = await runBarrierSessions(fx.tenantId, [
      `SELECT (public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 25, 'BDT', ${fx.l1}, '{}'::jsonb, '${keySame}') ->> 'pays_id')::bigint;`,
      `SELECT (public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 25, 'BDT', ${fx.l1}, '{}'::jsonb, '${keySame}') ->> 'pays_id')::bigint;`,
    ]);
    assertNoDeadlock(resSame, `MK-CONC-06 same iter ${i}`);
    if (!resSame[0].ok || !resSame[1].ok) {
      throw new Error(`MK-CONC-06 same iter ${i} failed: S1=${resSame[0].stderr} | S2=${resSame[1].stderr}`);
    }
    const p1 = Number(resSame[0].stdout.split('\n').pop());
    const p2 = Number(resSame[1].stdout.split('\n').pop());
    if (p1 !== p2) {
      throw new Error(`MK-CONC-06 same iter ${i}: expected same pays_id, got ${p1} vs ${p2}`);
    }

    const keyDiff = `conc-idem-diff-${i}-${Date.now()}`;
    const resDiff = await runBarrierSessions(fx.tenantId, [
      `SELECT (public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 25, 'BDT', ${fx.l1}, '{}'::jsonb, '${keyDiff}') ->> 'pays_id')::bigint;`,
      `SELECT (public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 30, 'BDT', ${fx.l1}, '{}'::jsonb, '${keyDiff}') ->> 'pays_id')::bigint;`,
    ]);
    assertNoDeadlock(resDiff, `MK-CONC-06 diff iter ${i}`);
    const okCount = resDiff.filter((r) => r.ok).length;
    const fail = resDiff.find((r) => !r.ok);
    if (okCount !== 1 || !fail?.stderr.includes('idempotency_conflict')) {
      throw new Error(`MK-CONC-06 diff iter ${i}: expected 1 ok + idempotency_conflict, got ok=${okCount}, err=${fail?.stderr}`);
    }
  }
}

async function testConc07(fx) {
  // MK-CONC-07: rpc_add_bills_to_bundle exclusivity race
  for (let i = 0; i < ITERATIONS; i++) {
    const b1 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 50);
    const bndsRes = await runPsql(`
      BEGIN;
      SELECT public._test_pgtap_auth();
      SELECT public._test_set_workspace_tenant(${fx.tenantId});
      SELECT jsonb_build_object(
        'bnd1', (public.rpc_create_bill_bundle(${fx.tenantId}, 'general', 'Bnd1', ${fx.custId}, 'BDT') -> 'bundle' ->> 'id')::bigint,
        'bnd2', (public.rpc_create_bill_bundle(${fx.tenantId}, 'general', 'Bnd2', ${fx.custId}, 'BDT') -> 'bundle' ->> 'id')::bigint
      )::text;
      COMMIT;
    `);
    if (!bndsRes.ok) throw new Error(`MK-CONC-07 setup failed: ${bndsRes.stderr}`);
    const { bnd1, bnd2 } = JSON.parse(bndsRes.stdout.split('\n').pop());
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_add_bills_to_bundle(${fx.tenantId}, ${bnd1}, ARRAY[${b1}]::bigint[]);`,
      `SELECT public.rpc_add_bills_to_bundle(${fx.tenantId}, ${bnd2}, ARRAY[${b1}]::bigint[]);`,
    ]);
    assertNoDeadlock(results, `MK-CONC-07 iter ${i}`);
    const okCount = results.filter((r) => r.ok).length;
    if (okCount !== 1) {
      throw new Error(`MK-CONC-07 iter ${i}: expected 1 ok, got ${okCount} (S1=${results[0].stderr} | S2=${results[1].stderr})`);
    }
  }
}

async function testConc08(fx) {
  // MK-CONC-08: rpc_close_cash_bundle vs rpc_deposit
  for (let i = 0; i < ITERATIONS; i++) {
    const lotRes = await runPsql(`
      BEGIN;
      SELECT public._test_pgtap_auth();
      SELECT public._test_set_workspace_tenant(${fx.tenantId});
      SELECT (public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 10, 'BDT', NULL) ->> 'pot_id')::bigint;
      COMMIT;
    `);
    if (!lotRes.ok) throw new Error(`MK-CONC-08 setup failed: ${lotRes.stderr}`);
    const lotId = Number(lotRes.stdout.split('\n').pop());
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_close_cash_bundle(${fx.tenantId}, ${fx.custId}, ${lotId});`,
      `SELECT public.rpc_deposit(${fx.tenantId}, ${fx.custId}, 50, 'BDT', ${lotId});`,
    ]);
    assertNoDeadlock(results, `MK-CONC-08 iter ${i}`);
    const st = await getBundleState(lotId);
    if (st.closed_at !== null && Number(st.amount) !== 0) {
      throw new Error(`MK-CONC-08 iter ${i}: invariant violated: closed_at=${st.closed_at}, amount=${st.amount}`);
    }
  }
}

async function testConc09(fx) {
  // MK-CONC-09: rpc_rollover_bill_bundle vs rpc_pay_bill
  for (let i = 0; i < ITERATIONS; i++) {
    await deposit(fx.tenantId, fx.custId, fx.l1, 100);
    const b1 = await createIssuedBill(fx.tenantId, fx.custId, fx.tenId, 100);
    const bndRes = await runPsql(`
      BEGIN;
      SELECT public._test_pgtap_auth();
      SELECT public._test_set_workspace_tenant(${fx.tenantId});
      SELECT (public.rpc_create_bill_bundle(${fx.tenantId}, 'general', 'RollBnd', ${fx.custId}, 'BDT', ARRAY[${b1}]::bigint[]) -> 'bundle' ->> 'id')::bigint;
      COMMIT;
    `);
    if (!bndRes.ok) throw new Error(`MK-CONC-09 setup failed: ${bndRes.stderr}`);
    const bndId = Number(bndRes.stdout.split('\n').pop());
    const results = await runBarrierSessions(fx.tenantId, [
      `SELECT public.rpc_rollover_bill_bundle(${fx.tenantId}, ${bndId});`,
      `SELECT public.rpc_pay_bill(${fx.tenantId}, ${b1}, ${fx.custId}, ${fx.l1}, 100, ${fx.l2});`,
    ]);
    assertNoDeadlock(results, `MK-CONC-09 iter ${i}`);
    // Pay must always succeed; rollover either succeeded before pay or failed with 0 open bills
    if (!results[1].ok) {
      throw new Error(`MK-CONC-09 iter ${i}: pay failed: ${results[1].stderr}`);
    }
    const due = await getBillDue(b1);
    if (due !== 0) {
      throw new Error(`MK-CONC-09 iter ${i}: expected due=0, got ${due}`);
    }
  }
}

async function testConc10(fx) {
  // MK-CONC-10: invoice_no counter contention across 5 concurrent sessions
  for (let i = 0; i < ITERATIONS; i++) {
    const bodies = Array.from({ length: 5 }, (_, k) => `
      SELECT public.rpc_create_bill(jsonb_build_object(
        'tenant_id', ${fx.tenantId},
        'kind', 'sales_invoice_wholesale',
        'from_profile_id', ${fx.custId},
        'to_profile_id', ${fx.tenId},
        'currency_code', 'BDT',
        'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'c${k}', 'quantity', 1, 'unit_price', 10))
      )) ->> 'invoice_no';
    `);
    const results = await runBarrierSessions(fx.tenantId, bodies);
    assertNoDeadlock(results, `MK-CONC-10 iter ${i}`);
    if (results.some((r) => !r.ok)) {
      throw new Error(`MK-CONC-10 iter ${i}: create_bill failed: ${results.filter((r) => !r.ok).map((r) => r.stderr).join(' | ')}`);
    }
    const invNos = results.map((r) => r.stdout.split('\n').pop());
    const unique = new Set(invNos);
    if (unique.size !== 5) {
      throw new Error(`MK-CONC-10 iter ${i}: duplicate invoice_no: ${invNos.join(', ')}`);
    }
    const seqs = invNos.map((n) => Number(n.split('-').pop())).sort((a, b) => a - b);
    for (let j = 1; j < seqs.length; j++) {
      if (seqs[j] !== seqs[j - 1] + 1) {
        throw new Error(`MK-CONC-10 iter ${i}: non-contiguous invoice_no seqs: ${seqs.join(', ')}`);
      }
    }
  }
}

const TESTS = [
  ['MK-CONC-01', 'Opposing rpc_pay_bills (deadlock freedom)', testConc01],
  ['MK-CONC-02', 'Multi-lot p_bundle_debits opposite order', testConc02],
  ['MK-CONC-03', 'rpc_void_pays vs rpc_revert_pays race', testConc03],
  ['MK-CONC-04', 'Double-spend race on cash_bundles', testConc04],
  ['MK-CONC-05', 'Double-pay race on bills', testConc05],
  ['MK-CONC-06', 'Concurrent idempotency_key race', testConc06],
  ['MK-CONC-07', 'rpc_add_bills_to_bundle exclusivity race', testConc07],
  ['MK-CONC-08', 'rpc_close_cash_bundle vs rpc_deposit', testConc08],
  ['MK-CONC-09', 'rpc_rollover_bill_bundle vs rpc_pay_bill', testConc09],
  ['MK-CONC-10', 'invoice_no counter contention (5 sessions)', testConc10],
];

let fx;
let passed = 0;
let failed = 0;
try {
  fx = await setupFixture();
  console.log(`Running Suite 10 (MK-CONC-01..10, ${ITERATIONS} iterations each) on tenant ${fx.tenantId}...`);
  for (const [id, desc, fn] of TESTS) {
    try {
      await fn(fx);
      console.log(`  PASS ${id}: ${desc}`);
      passed += 1;
    } catch (err) {
      console.error(`  FAIL ${id}: ${desc} -> ${err.message}`);
      failed += 1;
    }
  }
} finally {
  if (fx?.tenantId) {
    await cleanupFixture(fx.tenantId);
  }
}

console.log(`\nSuite 10 Summary: ${passed}/${TESTS.length} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);

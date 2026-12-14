#!/usr/bin/env node
/**
 * The Commons Goal & Task Sync CLI
 *
 * Commands:
 *   node scripts/commons-sync.mjs pull
 *   node scripts/commons-sync.mjs push [--file <path>]
 *   node scripts/commons-sync.mjs start <taskId>
 *   node scripts/commons-sync.mjs done <taskId> [--minutes <n>] [--note "<gfm>"] [--ref <ref>] [--no-push]
 */

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const ROOT = process.cwd();
const COMMONS_DIR = path.join(ROOT, '.commons');
const STATE_PATH = path.join(COMMONS_DIR, '.sync-state.json');
const GOAL_ID = 3;

function loadEnv() {
  const envPath = path.join(ROOT, '.env');
  if (!fs.existsSync(envPath)) return;
  const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const eq = trimmed.indexOf('=');
    if (eq === -1) continue;
    const key = trimmed.slice(0, eq).trim();
    let val = trimmed.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    if (!process.env[key]) process.env[key] = val;
  }
}

loadEnv();

const API_URL = (process.env.THE_COMMONS_API_URL || '').replace(/\/+$/, '');
const TOKEN = process.env.THE_COMMONS_GOAL_TOKEN || '';

if (!API_URL || !TOKEN) {
  console.error('Missing THE_COMMONS_API_URL or THE_COMMONS_GOAL_TOKEN in .env or environment.');
  process.exit(1);
}

function sha256(content) {
  return crypto.createHash('sha256').update(content).digest('hex');
}

function slugify(str) {
  return String(str || '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 60);
}

function readState() {
  if (!fs.existsSync(STATE_PATH)) {
    return { last_sync_at: null, files: {} };
  }
  return JSON.parse(fs.readFileSync(STATE_PATH, 'utf8'));
}

function writeState(state) {
  fs.mkdirSync(COMMONS_DIR, { recursive: true });
  fs.writeFileSync(STATE_PATH, JSON.stringify(state, null, 2) + '\n', 'utf8');
}

function writeJsonTracked(relPath, data, state, syncedAt, remoteUpdatedAt = null) {
  const absPath = path.join(ROOT, relPath);
  fs.mkdirSync(path.dirname(absPath), { recursive: true });
  const content = JSON.stringify(data, null, 2) + '\n';
  fs.writeFileSync(absPath, content, 'utf8');
  state.files[relPath] = {
    hash: sha256(content),
    last_synced_at: syncedAt,
    remote_updated_at: remoteUpdatedAt ?? data?.updated_at ?? null,
  };
}

async function api(method, endpoint, body) {
  const res = await fetch(`${API_URL}${endpoint}`, {
    method,
    headers: {
      Authorization: `Bearer ${TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = { raw: text };
  }
  if (!res.ok) {
    throw new Error(`${method} ${endpoint} failed (${res.status}): ${JSON.stringify(json)}`);
  }
  return json;
}

async function pull() {
  const state = readState();
  const qs = state.last_sync_at ? `?since=${encodeURIComponent(state.last_sync_at)}` : '';
  const data = await api('GET', `/goals/${GOAL_ID}/sync${qs}`);
  const syncedAt = data.server_time || new Date().toISOString();
  let updatedCount = 0;

  if (data.goal) {
    writeJsonTracked('.commons/goal.json', data.goal, state, syncedAt, data.goal.updated_at);
    updatedCount++;
  }
  if (Array.isArray(data.dod_items) && data.dod_items.length > 0) {
    const dodPath = path.join(ROOT, '.commons/dod.json');
    let existing = [];
    if (fs.existsSync(dodPath)) {
      try {
        const parsed = JSON.parse(fs.readFileSync(dodPath, 'utf8'));
        existing = Array.isArray(parsed) ? parsed : parsed.dod_items || [];
      } catch {
        existing = [];
      }
    }
    const byId = new Map(existing.map((item) => [item.id, item]));
    for (const item of data.dod_items) byId.set(item.id, item);
    const merged = Array.from(byId.values()).sort((a, b) => (a.id ?? 0) - (b.id ?? 0));
    writeJsonTracked('.commons/dod.json', merged, state, syncedAt, null);
    updatedCount++;
  }
  if (Array.isArray(data.milestones)) {
    for (const m of data.milestones) {
      const rel = `.commons/milestones/m-${m.id}-${slugify(m.title)}.json`;
      writeJsonTracked(rel, m, state, syncedAt, m.updated_at);
      updatedCount++;
    }
  }
  if (Array.isArray(data.modules)) {
    for (const mod of data.modules) {
      const rel = `.commons/modules/mod-${mod.id}-${slugify(mod.title)}.json`;
      writeJsonTracked(rel, mod, state, syncedAt, mod.updated_at);
      updatedCount++;
    }
  }

  state.last_sync_at = syncedAt;
  writeState(state);
  console.log(`Pulled ${updatedCount} changed file(s) (server_time=${syncedAt}).`);
}

function listLocalFiles(filterFile) {
  if (filterFile) {
    const rel = path.relative(ROOT, path.resolve(ROOT, filterFile));
    return fs.existsSync(path.join(ROOT, rel)) ? [rel] : [];
  }
  const files = [];
  if (fs.existsSync(path.join(COMMONS_DIR, 'goal.json'))) files.push('.commons/goal.json');
  if (fs.existsSync(path.join(COMMONS_DIR, 'dod.json'))) files.push('.commons/dod.json');
  for (const sub of ['milestones', 'modules']) {
    const dir = path.join(COMMONS_DIR, sub);
    if (!fs.existsSync(dir)) continue;
    for (const name of fs.readdirSync(dir).sort()) {
      if (name.endsWith('.json')) files.push(`.commons/${sub}/${name}`);
    }
  }
  return files;
}

async function push(filterFile) {
  const state = readState();
  const candidates = listLocalFiles(filterFile);
  const changed = candidates.filter((rel) => {
    const content = fs.readFileSync(path.join(ROOT, rel), 'utf8');
    const prev = state.files[rel]?.hash;
    return sha256(content) !== prev;
  });

  if (changed.length === 0) {
    console.log('No local changes to push.');
    return;
  }

  // Conflict check
  if (state.last_sync_at) {
    const remote = await api('GET', `/goals/${GOAL_ID}/sync?since=${encodeURIComponent(state.last_sync_at)}`);
    const conflicts = [];
    for (const rel of changed) {
      if (rel === '.commons/goal.json' && remote.goal && remote.goal.updated_at !== state.files[rel]?.remote_updated_at) {
        conflicts.push(rel);
      }
      if (rel === '.commons/dod.json' && Array.isArray(remote.dod_items) && remote.dod_items.length > 0) {
        const localRaw = JSON.parse(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
        const localItems = Array.isArray(localRaw) ? localRaw : localRaw.dod_items || [];
        const byId = new Map(localItems.map((i) => [i.id, i]));
        if (remote.dod_items.some((r) => byId.has(r.id) && r.updated_at !== byId.get(r.id)?.updated_at)) {
          conflicts.push(rel);
        }
      }
      if (rel.startsWith('.commons/milestones/') && Array.isArray(remote.milestones)) {
        const local = JSON.parse(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
        const r = remote.milestones.find((m) => m.id === local.id);
        if (r && r.updated_at !== state.files[rel]?.remote_updated_at) conflicts.push(rel);
      }
      if (rel.startsWith('.commons/modules/') && Array.isArray(remote.modules)) {
        const local = JSON.parse(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
        const r = remote.modules.find((m) => m.id === local.id);
        if (r && r.updated_at !== state.files[rel]?.remote_updated_at) conflicts.push(rel);
      }
    }
    if (conflicts.length > 0) {
      console.error(`Conflict detected on: ${conflicts.join(', ')}. Run pull first.`);
      process.exit(1);
    }
  }

  const now = new Date().toISOString();
  for (const rel of changed) {
    const abs = path.join(ROOT, rel);
    const data = JSON.parse(fs.readFileSync(abs, 'utf8'));

    if (rel === '.commons/goal.json') {
      const updated = await api('PATCH', `/goals/${GOAL_ID}`, {
        title: data.title,
        north_star: data.north_star,
        final_outcome: data.final_outcome,
        status: data.status,
      });
      writeJsonTracked(rel, updated, state, now, updated.updated_at);
    } else if (rel === '.commons/dod.json') {
      const items = Array.isArray(data) ? data : data.dod_items || [];
      const saved = [];
      for (const item of items) {
        const payload = {
          milestone_id: item.milestone_id ?? null,
          criterion: item.criterion,
          sort_order: item.sort_order,
          is_done: item.is_done,
        };
        const res = item.id
          ? await api('PATCH', `/dod/${item.id}`, payload)
          : await api('POST', `/goals/${GOAL_ID}/dod`, payload);
        saved.push(res);
      }
      saved.sort((a, b) => (a.id ?? 0) - (b.id ?? 0));
      writeJsonTracked(rel, saved, state, now, null);
    } else if (rel.startsWith('.commons/milestones/')) {
      const payload = {
        title: data.title,
        description: data.description,
        status: data.status,
        retrospective_note: data.retrospective_note,
      };
      const updated = data.id
        ? await api('PATCH', `/milestones/${data.id}`, payload)
        : await api('POST', `/goals/${GOAL_ID}/milestones`, payload);
      writeJsonTracked(rel, updated, state, now, updated.updated_at);
    } else if (rel.startsWith('.commons/modules/')) {
      const payload = {
        milestone_id: data.milestone_id,
        title: data.title,
        description: data.description,
        status: data.status,
      };
      const updated = data.id
        ? await api('PATCH', `/modules/${data.id}`, payload)
        : await api('POST', `/goals/${GOAL_ID}/modules`, payload);
      if (Array.isArray(data.tasks)) {
        updated.tasks = [];
        for (const t of data.tasks) {
          const tPayload = {
            module_id: updated.id,
            title: t.title,
            tag: t.tag || 'feature',
            priority: t.priority || 'medium',
            description: t.description,
            acceptance_note: t.acceptance_note,
            resolution_note: t.resolution_note,
            status: t.status,
            estimated_minutes: t.estimated_minutes,
            actual_minutes: t.actual_minutes,
            external_ref: t.external_ref,
          };
          const savedTask = t.id
            ? await api('PATCH', `/tasks/${t.id}`, tPayload)
            : await api('POST', `/goals/${GOAL_ID}/tasks`, tPayload);
          if (t.priority && !savedTask.priority) savedTask.priority = t.priority;
          updated.tasks.push(savedTask);
        }
      }
      writeJsonTracked(rel, updated, state, now, updated.updated_at);
    }
    console.log(`Pushed ${rel}`);
  }

  writeState(state);
}

function updateLocalTask(taskId, patch, syncIfClean = false) {
  const modDir = path.join(COMMONS_DIR, 'modules');
  if (!fs.existsSync(modDir)) return null;
  for (const name of fs.readdirSync(modDir)) {
    if (!name.endsWith('.json')) continue;
    const rel = `.commons/modules/${name}`;
    const abs = path.join(ROOT, rel);
    const beforeContent = fs.readFileSync(abs, 'utf8');
    const mod = JSON.parse(beforeContent);
    if (!Array.isArray(mod.tasks)) continue;
    const idx = mod.tasks.findIndex((t) => String(t.id) === String(taskId));
    if (idx !== -1) {
      mod.tasks[idx] = { ...mod.tasks[idx], ...patch };
      const afterContent = JSON.stringify(mod, null, 2) + '\n';
      fs.writeFileSync(abs, afterContent, 'utf8');
      if (syncIfClean) {
        const state = readState();
        if (state.files[rel]?.hash === sha256(beforeContent)) {
          state.files[rel].hash = sha256(afterContent);
          state.files[rel].last_synced_at = new Date().toISOString();
          writeState(state);
        }
      }
      return rel;
    }
  }
  return null;
}

async function main() {
  const args = process.argv.slice(2);
  const cmd = args[0];

  if (cmd === 'pull') {
    await pull();
    return;
  }
  if (cmd === 'push') {
    const fileIdx = args.indexOf('--file');
    await push(fileIdx !== -1 ? args[fileIdx + 1] : null);
    return;
  }
  if (cmd === 'start' && args[1]) {
    const taskId = args[1];
    const saved = await api('PATCH', `/tasks/${taskId}`, { status: 'in_progress' });
    const rel = updateLocalTask(taskId, saved || { status: 'in_progress' }, true);
    console.log(`Started task ${taskId}${rel ? ` (${rel})` : ''}`);
    return;
  }
  if (cmd === 'done' && args[1]) {
    const taskId = args[1];
    const getArg = (flag) => {
      const i = args.indexOf(flag);
      return i !== -1 ? args[i + 1] : undefined;
    };
    const minutes = getArg('--minutes');
    const note = getArg('--note');
    const ref = getArg('--ref');
    const noPush = args.includes('--no-push');
    const patch = {
      status: 'done',
      ...(minutes !== undefined ? { actual_minutes: Number(minutes) } : {}),
      ...(note !== undefined ? { resolution_note: note } : {}),
      ...(ref !== undefined ? { external_ref: ref } : {}),
    };
    if (!noPush) {
      const saved = await api('PATCH', `/tasks/${taskId}`, patch);
      const rel = updateLocalTask(taskId, saved || patch, true);
      console.log(`Completed task ${taskId}${rel ? ` (${rel})` : ''}`);
    } else {
      const rel = updateLocalTask(taskId, patch, false);
      console.log(`Completed task ${taskId}${rel ? ` (${rel})` : ''} (local only)`);
    }
    return;
  }

  console.error('Usage: commons-sync.mjs <pull | push [--file <path>] | start <taskId> | done <taskId> [--minutes <n>] [--note "<gfm>"] [--ref <ref>] [--no-push]>');
  process.exit(1);
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(1);
});

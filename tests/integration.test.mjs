import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const root = process.env.DOMAIN_TMP;
const { EditorStore } = require(path.join(root, 'state/EditorStore.js'));
const { PlanRepository } = require(path.join(root, 'repository/PlanRepository.js'));
const { FixedClock, FixedIdSource, UniqueIdSource } = require(path.join(root, 'platform/Ids.js'));
const { InputAdapter } = require(path.join(root, 'render/InputAdapter.js'));
const { Viewport } = require(path.join(root, 'domain/Geometry.js'));
const { TemplateCatalog } = require(path.join(root, 'catalog/TemplateCatalog.js'));
const time = '2026-11-09T02:00:00.000Z';
let passed = 0;
let failed = 0;

async function test(name, run) {
  try {
    await run();
    passed++;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed++;
    console.error(`FAIL  ${name}\n${error.stack}`);
  }
}

class MemoryStore {
  files = new Map();
  failWrites = false;
  async listNames() { return [...this.files.keys()]; }
  async readUtf8(name) {
    if (!this.files.has(name)) throw new Error('missing');
    return this.files.get(name);
  }
  async writeNewUtf8AndFlush(name, content) {
    if (this.failWrites) throw new Error('disk full');
    if (this.files.has(name)) throw new Error('already exists');
    this.files.set(name, content);
  }
  async renameToAbsent(source, target) {
    if (!this.files.has(source) || this.files.has(target)) throw new Error('rename failed');
    this.files.set(target, this.files.get(source));
    this.files.delete(source);
  }
  async removeIfExists(name) { this.files.delete(name); }
}

function makeStore(ids = new FixedIdSource()) {
  const result = EditorStore.create('dorm', new FixedClock(time), ids);
  assert.equal(result.ok, true);
  return result.value;
}

async function save(store, repository, name) {
  const prepared = store.prepareSave(name);
  assert.equal(prepared.ok, true);
  assert.equal(store.beginSave(), true);
  const result = await repository.save(prepared.value);
  if (result.ok) store.acceptSave(result.value);
  else store.failSave();
  return result;
}

console.log('\nModule integration tests');

await test('loaded plan IDs stay reserved across app sessions and same-name saves', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock(time));
  const first = makeStore();
  await save(first, repository, '同名方案');
  const ids = new UniqueIdSource(new FixedIdSource());
  ids.reserve((await repository.list()).value.existingIds);
  const second = makeStore(ids);
  assert.notEqual(second.view().plan.id, first.view().plan.id);
  await save(second, repository, '同名方案');
  assert.equal((await repository.list()).value.plans.length, 2);
});

await test('unreadable and future-version files reserve IDs and cannot be overwritten', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock(time));
  const original = makeStore().prepareSave('原方案').value;
  const future = JSON.stringify({ ...original, schemaVersion: 2 });
  files.files.set(`${original.id}.json`, future);
  files.files.set('plan-2.json', '{');
  const listed = (await repository.list()).value;
  assert.equal(listed.plans.length, 0);
  assert.equal(listed.warnings.length, 2);
  const ids = new UniqueIdSource(new FixedIdSource());
  ids.reserve(listed.existingIds);
  assert.equal(makeStore(ids).view().plan.id, 'plan-3');
  const result = await repository.save(original);
  assert.equal(result.error.code, 'UNSUPPORTED_VERSION');
  assert.equal(files.files.get(`${original.id}.json`), future);
});

await test('backward system clocks cannot move a saved plan timestamp backward', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock('2026-11-08T02:00:00.000Z'));
  const store = makeStore();
  const prepared = store.prepareSave('时钟回拨').value;
  prepared.updatedAt = '2026-11-10T02:00:00.000Z';
  const saved = await repository.save(prepared);
  assert.equal(saved.ok, true);
  assert.equal(saved.value.updatedAt, prepared.updatedAt);
  assert.equal((await repository.load(saved.value.id)).value.createdAt, time);
});

await test('invalid clock values fail before writing or altering saved state', async () => {
  const files = new MemoryStore();
  const store = makeStore();
  const repository = new PlanRepository(files, new FixedClock('invalid-time'));
  const before = store.view();
  const result = await save(store, repository, '时间异常');
  assert.equal(result.ok, false);
  assert.equal(result.error.code, 'WRITE_FAILED');
  assert.equal(files.files.size, 0);
  assert.deepEqual(store.view().plan, before.plan);
  assert.equal(store.view().isSaving, false);
  assert.equal(store.view().isDirty, true);
});

await test('a throwing clock returns a failure and releases the editor save lock', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, { now() { throw new Error('clock unavailable'); } });
  const store = makeStore();
  const result = await save(store, repository, '异常时钟');
  assert.equal(result.error.code, 'WRITE_FAILED');
  assert.equal(store.isEditable(), true);
  assert.equal(store.view().isDirty, true);
  assert.equal(files.files.size, 0);
});

await test('canvas-local cumulative input reaches the store once and undoes as one edit', () => {
  const store = makeStore();
  store.add('chair');
  const id = store.view().selectedItemId;
  const viewport = Viewport.fit(TemplateCatalog.find('dorm'), 340, 260, 20);
  const input = new InputAdapter();
  input.pointerDown(store.view().plan.items, viewport, viewport.toCanvasX(300), viewport.toCanvasY(200));
  assert.equal(input.beginPan(), id);
  store.beginDrag(id);
  for (const [x, y] of [[10, 5], [20, 10], [25, -10]]) {
    const delta = input.cumulativeDelta(x, y);
    store.updateDrag(delta.x, delta.y);
  }
  assert.equal(input.endPan(), true);
  store.endDrag();
  assert.equal(store.view().plan.items[0].x, 350);
  assert.equal(store.view().plan.items[0].y, 180);
  store.undo();
  assert.equal(store.view().plan.items[0].x, 300);
  assert.equal(store.view().plan.items[0].y, 200);
  store.undo();
  assert.equal(store.view().plan.items.length, 0);
});

await test('save locks edits, keeps detached previews and preserves undo/redo dirty state', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock(time));
  const store = makeStore();
  store.add('desk');
  const id = store.view().selectedItemId;
  store.move(id, 100, 100);
  const prepared = store.prepareSave('布局 B').value;
  assert.equal(store.beginSave(), true);
  store.move(id, 150, 150);
  assert.equal(store.view().plan.items[0].x, 100);
  const saved = await repository.save(prepared);
  store.acceptSave(saved.value);
  assert.equal(store.view().isDirty, false);
  const preview = (await repository.list()).value.plans[0].plan;
  store.undo();
  assert.equal(store.view().plan.items[0].x, 300);
  assert.equal(store.view().isDirty, true);
  assert.equal(preview.items[0].x, 100);
  store.redo();
  assert.equal(store.view().isDirty, false);
  store.move(id, 250, 200);
  assert.equal((await repository.load(saved.value.id)).value.items[0].x, 100);
});

await test('failed writes leave history and previous saved layout available for retry', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock(time));
  const store = makeStore();
  store.add('chair');
  assert.equal((await save(store, repository, '原方案')).ok, true);
  const id = store.view().selectedItemId;
  store.move(id, 180, 180);
  files.failWrites = true;
  assert.equal((await save(store, repository, '新名称')).ok, false);
  assert.equal(store.view().plan.name, '原方案');
  assert.equal(store.view().isDirty, true);
  assert.equal(store.view().canUndo, true);
  store.undo();
  assert.equal(store.view().isDirty, false);
  store.redo();
  files.failWrites = false;
  assert.equal((await save(store, repository, '新名称')).ok, true);
  assert.equal(store.view().isDirty, false);
});

await test('a disposed editor ignores an in-flight save completion and publishes no stale view', async () => {
  const files = new MemoryStore();
  const repository = new PlanRepository(files, new FixedClock(time));
  const store = makeStore();
  store.add('plant');
  const prepared = store.prepareSave('异步保存').value;
  store.beginSave();
  let notifications = 0;
  store.subscribe(() => { notifications++; });
  const saving = repository.save(prepared);
  store.dispose();
  const before = store.view();
  const count = notifications;
  store.acceptSave((await saving).value);
  assert.equal(notifications, count);
  assert.deepEqual(store.view(), before);
  assert.equal((await repository.list()).value.plans.length, 1);
});

console.log(`\nIntegration: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

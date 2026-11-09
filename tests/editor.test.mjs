import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
const { SpacePlan, PlacedItem, LayoutSnapshot, HistoryEntry } = require(path.join(root, 'model/SpacePlan.js'));
const { EditorEngine } = require(path.join(root, 'domain/EditorEngine.js'));
const { HistoryManager } = require(path.join(root, 'domain/HistoryManager.js'));
const { EditorStore } = require(path.join(root, 'state/EditorStore.js'));
const { FixedClock, FixedIdSource } = require(path.join(root, 'platform/Ids.js'));
const now = '2026-11-09T02:00:00.000Z';
const clock = () => new FixedClock(now);
let passed = 0;
let failed = 0;

function test(name, fn) {
  try {
    fn();
    passed++;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed++;
    console.error(`FAIL  ${name}\n      ${error.stack}`);
  }
}

function makeEngine(ids = new FixedIdSource()) {
  const result = EditorEngine.create('dorm', clock(), ids);
  assert.equal(result.ok, true);
  return result.value;
}

function item(id = 'item-existing', scale = 1.234) {
  return new PlacedItem(id, 'desk', 200, 200, 120, 60, scale, 0);
}

function plan(items = [item()]) {
  return new SpacePlan(1, 'plan-existing', '已有方案', 'dorm', items, now, now);
}

function assertSame(engine, before) {
  assert.deepEqual(engine.view(), before);
}

console.log('M-02 editor and store tests');

test('all public model reads are isolated from the editor and saved baseline', () => {
  const source = plan();
  const engine = EditorEngine.open(source, clock(), new FixedIdSource()).value;
  engine.select('item-existing');
  source.items[0].x = -999;
  const view = engine.view();
  view.plan.items[0].scale = 2;
  view.conflicts.push({ kind: 'fake', itemIds: [] });
  engine.currentPlan().items[0].y = -999;
  engine.selectedItem().x = -999;
  engine.templateInfo().width = 1;
  assert.equal(engine.currentPlan().items[0].x, 200);
  assert.equal(engine.currentPlan().items[0].y, 200);
  assert.equal(engine.currentPlan().items[0].scale, 1.234);
  assert.equal(engine.templateInfo().width, 600);
  assert.equal(engine.view().isDirty, false);
});

test('undo and redo restore selection before and after adding or removing', () => {
  const engine = makeEngine();
  engine.add('bed');
  const first = engine.view().selectedItemId;
  engine.add('chair');
  const second = engine.view().selectedItemId;
  engine.undo();
  assert.equal(engine.view().selectedItemId, first);
  engine.redo();
  assert.equal(engine.view().selectedItemId, second);
  engine.remove(second);
  assert.equal(engine.view().selectedItemId, '');
  engine.undo();
  assert.equal(engine.view().selectedItemId, second);
  engine.remove(first);
  assert.equal(engine.view().selectedItemId, second);
});

test('invalid target commands do not mutate layout, selection, revision or redo', () => {
  const engine = makeEngine();
  engine.add('chair');
  const before = engine.view();
  for (const run of [
    () => engine.add('missing'), () => engine.select('missing'),
    () => engine.move('missing', 10, 10), () => engine.transform('missing', 1, 0),
    () => engine.remove('missing'), () => engine.beginDrag('missing')
  ]) {
    assert.equal(run().ok, false);
    assertSame(engine, before);
  }
});

test('same position, transform and selection keep revision and redo unchanged', () => {
  const engine = makeEngine();
  engine.add('chair');
  const id = engine.view().selectedItemId;
  engine.move(id, 100, 100);
  engine.undo();
  const before = engine.view();
  engine.select(id);
  engine.move(id, 300, 200);
  engine.transform(id, 1, 0);
  assertSame(engine, before);
  engine.clearSelection();
  const cleared = engine.view();
  engine.select('');
  assertSame(engine, cleared);
  assert.equal(engine.view().canRedo, true);
});

test('cumulative drag displacement is based on the initial center exactly once', () => {
  const engine = makeEngine();
  engine.add('chair');
  const id = engine.view().selectedItemId;
  engine.beginDrag(id);
  assert.equal(engine.view().isDragging, true);
  assert.equal(engine.view().canUndo, false);
  engine.updateDrag(10, 20);
  engine.updateDrag(25, -10);
  engine.updateDrag(25, -10);
  assert.equal(engine.view().plan.items[0].x, 325);
  assert.equal(engine.view().plan.items[0].y, 190);
  engine.endDrag();
  assert.equal(engine.view().isDragging, false);
  engine.undo();
  assert.equal(engine.view().plan.items[0].x, 300);
  engine.undo();
  assert.equal(engine.view().plan.items.length, 0);
});

test('invalid drag numbers preserve the active transaction and its last valid position', () => {
  const engine = makeEngine();
  engine.add('chair');
  engine.beginDrag(engine.view().selectedItemId);
  engine.updateDrag(10, 20);
  const before = engine.view();
  for (const [dx, dy] of [[NaN, 0], [0, Infinity], [-Infinity, 0]]) {
    assert.equal(engine.updateDrag(dx, dy).error.code, 'INVALID_TRANSFORM');
    assertSame(engine, before);
  }
  engine.cancelDrag();
  assert.equal(engine.view().plan.items[0].x, 300);
});

test('a zero movement or canceled drag preserves redo and restores selection', () => {
  const engine = makeEngine();
  engine.add('chair');
  const id = engine.view().selectedItemId;
  engine.move(id, 100, 100);
  engine.undo();
  engine.clearSelection();
  engine.beginDrag(id);
  engine.updateDrag(10, 20);
  engine.updateDrag(0, 0);
  engine.endDrag();
  assert.equal(engine.view().canRedo, true);
  engine.clearSelection();
  engine.beginDrag(id);
  engine.updateDrag(-999, 999);
  engine.cancelDrag();
  assert.equal(engine.view().selectedItemId, '');
  assert.equal(engine.view().plan.items[0].x, 300);
  assert.equal(engine.view().canRedo, true);
});

test('dragging rejects save and ignores every unrelated edit and selection', () => {
  const engine = makeEngine();
  engine.add('chair');
  const id = engine.view().selectedItemId;
  engine.beginDrag(id);
  const before = engine.view();
  engine.add('bed'); engine.select(''); engine.clearSelection();
  engine.move(id, 100, 100); engine.transform(id, 2, 90); engine.remove(id);
  engine.scaleBy(id, .1); engine.rotate(id, 90); engine.undo(); engine.redo();
  engine.beginDrag(id);
  assert.equal(engine.prepareSave('被阻止').ok, false);
  assert.equal(engine.beginSave(), false);
  assertSame(engine, before);
  engine.cancelDrag();
});

test('saving locks editing and failed saving retains layout, history and dirty baseline', () => {
  const engine = EditorEngine.open(plan(), clock(), new FixedIdSource()).value;
  engine.select('item-existing');
  engine.move('item-existing', 150, 150);
  assert.equal(engine.beginSave(), true);
  const before = engine.view();
  engine.add('plant'); engine.move('item-existing', 100, 100);
  engine.select(''); engine.clearSelection(); engine.remove('item-existing');
  engine.rotate('item-existing', 90); engine.scaleBy('item-existing', .1);
  engine.beginDrag('item-existing'); engine.undo(); engine.redo();
  assert.equal(engine.beginSave(), false);
  assertSame(engine, before);
  engine.failSave();
  assert.equal(engine.view().isDirty, true);
  assert.equal(engine.view().isSaving, false);
  engine.undo();
  assert.equal(engine.view().isDirty, false);
});

test('save retains history and undo or redo recalculates dirty state around the saved layout', () => {
  const engine = EditorEngine.open(plan(), clock(), new FixedIdSource()).value;
  engine.move('item-existing', 150, 150);
  const saved = engine.prepareSave('新名称').value;
  engine.beginSave();
  engine.acceptSave(saved);
  assert.equal(engine.view().isDirty, false);
  engine.undo();
  assert.equal(engine.view().isDirty, true);
  assert.equal(engine.view().plan.name, '新名称');
  engine.redo();
  assert.equal(engine.view().isDirty, false);
});

test('unrelated or changed-layout save callbacks cannot overwrite the session', () => {
  const engine = makeEngine();
  engine.add('chair');
  const saved = engine.prepareSave('有效保存').value;
  engine.beginSave();
  const before = engine.view();
  const other = saved.clone();
  other.id = 'different-plan';
  engine.acceptSave(other);
  assertSame(engine, before);
  const altered = saved.clone();
  altered.items[0].x = 0;
  engine.acceptSave(altered);
  assertSame(engine, before);
  engine.acceptSave(saved);
  assert.equal(engine.view().isDirty, false);
});

test('dispose cancels a temporary drag and makes stale edits and save callbacks inert', () => {
  const engine = makeEngine();
  engine.add('chair');
  const id = engine.view().selectedItemId;
  const saved = engine.prepareSave('失效回调').value;
  engine.beginDrag(id);
  engine.updateDrag(100, 100);
  engine.dispose();
  assert.equal(engine.view().plan.items[0].x, 300);
  const before = engine.view();
  engine.add('bed'); engine.clearSelection(); engine.select('');
  engine.move(id, 0, 0); engine.beginDrag(id); engine.updateDrag(5, 5);
  engine.endDrag(); engine.cancelDrag(); engine.beginSave();
  engine.acceptSave(saved); engine.failSave(); engine.dispose();
  assert.equal(engine.isEditable(), false);
  assert.equal(engine.prepareSave('失效').ok, false);
  assertSame(engine, before);
});

test('scale buttons preserve a saved fractional scale and reject non-finite increments', () => {
  const engine = EditorEngine.open(plan(), clock(), new FixedIdSource()).value;
  assert.equal(engine.view().plan.items[0].scale, 1.234);
  engine.scaleBy('item-existing', .1);
  assert.equal(engine.view().plan.items[0].scale, 1.334);
  engine.scaleBy('item-existing', -.1);
  assert.equal(engine.view().plan.items[0].scale, 1.234);
  const before = engine.view();
  assert.equal(engine.scaleBy('item-existing', Infinity).error.code, 'INVALID_TRANSFORM');
  assert.equal(engine.rotate('item-existing', 45).error.code, 'INVALID_TRANSFORM');
  assertSame(engine, before);
  engine.rotate('item-existing', -450);
  assert.equal(engine.view().plan.items[0].rotation, 270);
});

test('history owns entries on push and return without retaining external references', () => {
  const manager = new HistoryManager();
  const before = new LayoutSnapshot('dorm', [item()]);
  const after = new LayoutSnapshot('dorm', [item()]);
  after.items[0].x = 250;
  const entry = new HistoryEntry('移动', before, after, '', 'item-existing');
  manager.push(entry);
  entry.before.items[0].x = -100;
  entry.after.items[0].x = -100;
  const undone = manager.undo();
  assert.equal(undone.before.items[0].x, 200);
  undone.after.items[0].x = -200;
  assert.equal(manager.redo().after.items[0].x, 250);
});

test('item ID collisions retry against loaded and previously used IDs with a bounded failure', () => {
  const generated = ['item-existing', 'item-fresh', 'item-fresh', 'item-other'];
  const ids = { next: () => generated.shift() || 'item-other' };
  const engine = EditorEngine.open(plan(), clock(), ids).value;
  engine.add('chair');
  assert.equal(engine.view().selectedItemId, 'item-fresh');
  engine.remove('item-fresh');
  engine.add('chair');
  assert.equal(engine.view().selectedItemId, 'item-other');
  const before = engine.view();
  assert.equal(engine.add('chair').error.code, 'CORRUPT_DATA');
  assertSame(engine, before);
});

test('injected ID and clock failures are mapped to results without mutating state', () => {
  const throwing = { next() { throw new Error('exhausted'); } };
  assert.equal(EditorEngine.create('dorm', clock(), throwing).error.code, 'CORRUPT_DATA');
  const engine = EditorEngine.open(plan(), clock(), throwing).value;
  const before = engine.view();
  assert.equal(engine.add('chair').error.code, 'CORRUPT_DATA');
  assertSame(engine, before);
  const brokenClock = { now() { throw new Error('clock'); } };
  const engineWithClock = EditorEngine.open(plan(), brokenClock, new FixedIdSource()).value;
  assert.equal(engineWithClock.prepareSave('时间失败').error.code, 'CORRUPT_DATA');
});

test('save timestamps remain monotonic when the clock runs backwards', () => {
  const source = plan();
  source.updatedAt = '2026-11-10T02:00:00.000Z';
  const engine = EditorEngine.open(source, clock(), new FixedIdSource()).value;
  assert.equal(engine.prepareSave('时间回退').value.updatedAt, source.updatedAt);
});

test('store sends an immediate independent snapshot and only effective later updates', () => {
  const store = EditorStore.create('dorm', clock(), new FixedIdSource()).value;
  let firstCalls = 0;
  let secondCalls = 0;
  const unsubscribe = store.subscribe((view) => {
    firstCalls++;
    view.plan.name = 'subscriber mutation';
    if (view.plan.items.length) view.plan.items[0].x = -100;
  });
  store.subscribe((view) => {
    secondCalls++;
    assert.equal(view.plan.name, '');
    if (view.plan.items.length) assert.equal(view.plan.items[0].x, 300);
  });
  assert.equal(firstCalls, 1);
  assert.equal(secondCalls, 1);
  store.add('chair');
  const id = store.view().selectedItemId;
  store.select(id);
  store.move(id, 300, 200);
  assert.equal(firstCalls, 2);
  assert.equal(secondCalls, 2);
  unsubscribe(); unsubscribe();
  store.add('plant');
  assert.equal(firstCalls, 2);
  assert.equal(secondCalls, 3);
  store.dispose();
  store.add('chair');
  let staleCalls = 0;
  store.subscribe(() => staleCalls++);
  assert.equal(secondCalls, 3);
  assert.equal(staleCalls, 0);
});

console.log(`\nM-02: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

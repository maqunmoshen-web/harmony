import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const root = process.env.DOMAIN_TMP;
if (!root) {
  throw new Error('DOMAIN_TMP is not set; run tests via tests/run-domain-tests.mjs');
}

async function load(relative) {
  const module = await import(pathToFileURL(path.join(root, relative)).href);
  return module.default ?? module;
}

const models = await load('model/SpacePlan.js');
const errors = await load('model/Errors.js');
const validation = await load('model/Validation.js');
const templateCatalog = await load('catalog/TemplateCatalog.js');
const itemCatalog = await load('catalog/ItemCatalog.js');
const geometry = await load('domain/Geometry.js');
const validator = await load('domain/LayoutValidator.js');
const history = await load('domain/HistoryManager.js');
const engineModule = await load('domain/EditorEngine.js');
const ids = await load('platform/Ids.js');
const codec = await load('repository/PlanCodec.js');
const repositoryModule = await load('repository/PlanRepository.js');

const {
  SpacePlan, PlacedItem, SpaceConstants, LayoutSnapshot, HistoryEntry,
  EditorViewState, ConflictKind
} = models;
const { Validation } = validation;
const { TemplateCatalog } = templateCatalog;
const { ItemCatalog } = itemCatalog;
const { Geometry, Viewport } = geometry;
const { LayoutValidator } = validator;
const { HistoryManager } = history;
const { EditorEngine } = engineModule;
const { FixedClock, FixedIdSource } = ids;
const { PlanCodec } = codec;
const { PlanRepository } = repositoryModule;

let passed = 0;
let failed = 0;

async function test(name, fn) {
  try {
    await fn();
    passed += 1;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed += 1;
    console.error(`FAIL  ${name}`);
    console.error(`      ${error.message}`);
  }
}

function planOf(templateId, items) {
  return new SpacePlan(1, 'plan-test', '测试方案', templateId, items,
    '2026-11-09T02:00:00.000Z', '2026-11-09T02:00:00.000Z');
}

function item(id, typeId, x, y, width, height, scale = 1, rotation = 0) {
  return new PlacedItem(id, typeId, x, y, width, height, scale, rotation);
}

console.log('Space Studio domain tests');

await test('catalog exposes two templates and six item types with unique ids', () => {
  const templates = TemplateCatalog.list();
  const items = ItemCatalog.list();
  assert.equal(templates.length, 2);
  assert.equal(items.length, 6);
  assert.equal(new Set(templates.map((t) => t.id)).size, 2);
  assert.equal(new Set(items.map((i) => i.id)).size, 6);
  assert.equal(TemplateCatalog.find('dorm').width, 600);
  assert.equal(ItemCatalog.find('bed').baseHeight, 200);
});

await test('name validation counts Unicode code points', () => {
  assert.equal(Validation.codePointLength('A😀'), 2);
  assert.equal(Validation.codePointLength('😀😀'), 2);
  assert.equal(Validation.isValidName('  '), false);
  assert.equal(Validation.isValidName('a'.repeat(30)), true);
  assert.equal(Validation.isValidName('a'.repeat(31)), false);
  assert.equal(Validation.isValidName('A😀'), true);
  assert.equal(Validation.normalizeName('  合法名称  '), '合法名称');
});

await test('rotation swaps footprint only at 90 and 270 degrees', () => {
  const bed = item('b', 'bed', 300, 200, 120, 200, 1, 0);
  let rect = Geometry.itemRect(bed);
  assert.deepEqual([rect.x, rect.y, rect.width, rect.height], [240, 100, 120, 200]);
  bed.rotation = 90;
  rect = Geometry.itemRect(bed);
  assert.deepEqual([rect.x, rect.y, rect.width, rect.height], [200, 140, 200, 120]);
  bed.rotation = 180;
  rect = Geometry.itemRect(bed);
  assert.deepEqual([rect.x, rect.y, rect.width, rect.height], [240, 100, 120, 200]);
  bed.rotation = 270;
  rect = Geometry.itemRect(bed);
  assert.deepEqual([rect.x, rect.y, rect.width, rect.height], [200, 140, 200, 120]);
});

await test('viewport fits and converts both directions', () => {
  const template = TemplateCatalog.find('dorm');
  const viewport = Viewport.fit(template, 340, 260, 20);
  assert.equal(viewport.valid, true);
  assert.equal(Math.round(viewport.scale * 100) / 100, 0.5);
  assert.equal(Math.round(viewport.offsetX), 20);
  assert.equal(Math.round(viewport.offsetY), 30);
  assert.equal(Math.round(viewport.toCanvasX(120)), 80);
  assert.equal(Math.round(viewport.toCanvasY(80)), 70);
  assert.equal(Math.round(viewport.toWorldX(80)), 120);
  assert.equal(Math.round(viewport.toWorldY(70)), 80);
});

await test('center clamping keeps the center inside without fixing edges', () => {
  const template = TemplateCatalog.find('dorm');
  const clamped = Geometry.clampCenter(template, -50, 900);
  assert.equal(clamped.x, 0);
  assert.equal(clamped.y, 400);
});

await test('out-of-bounds uses the 0.001 tolerance', () => {
  const template = TemplateCatalog.find('dorm');
  const chair = item('c', 'chair', 24.998, 25, 50, 50);
  assert.equal(LayoutValidator.check(template, [chair]).length, 1);
  chair.x = 24.9995;
  assert.equal(LayoutValidator.check(template, [chair]).length, 0);
  chair.x = 25;
  assert.equal(LayoutValidator.check(template, [chair]).length, 0);
});

await test('overlap is reported only above one logical square unit', () => {
  const template = TemplateCatalog.find('dorm');
  const a = item('a', 'chair', 100, 100, 10, 10);
  const b = item('b', 'chair', 109.9, 100, 10, 10);
  assert.equal(LayoutValidator.check(template, [a, b]).length, 0);
  b.x = 109.8;
  const conflicts = LayoutValidator.check(template, [a, b]);
  assert.equal(conflicts.length, 1);
  assert.equal(conflicts[0].kind, ConflictKind.OVERLAP);
  assert.deepEqual(conflicts[0].itemIds, ['a', 'b']);
});

await test('rotated footprint triggers out-of-bounds when its edges overflow', () => {
  const template = TemplateCatalog.find('dorm');
  const bed = item('b', 'bed', 70, 100, 120, 200, 1, 0);
  assert.equal(LayoutValidator.check(template, [bed]).length, 0);
  bed.rotation = 90;
  assert.equal(LayoutValidator.check(template, [bed]).length, 1);
});

await test('each overlapping pair is reported once and conflicts can combine', () => {
  const template = TemplateCatalog.find('dorm');
  const items = [
    item('a', 'chair', 100, 100, 50, 50),
    item('b', 'chair', 110, 100, 50, 50),
    item('c', 'chair', 120, 100, 50, 50)
  ];
  const conflicts = LayoutValidator.check(template, items);
  const overlaps = conflicts.filter((c) => c.kind === ConflictKind.OVERLAP);
  assert.equal(overlaps.length, 3);
  const pairs = new Set(overlaps.map((c) => c.itemIds.join('|')));
  assert.equal(pairs.size, 3);
});

await test('history caps at 50 entries and clears redo on new edits', () => {
  const manager = new HistoryManager();
  const make = (label) => {
    const before = new LayoutSnapshot('dorm', []);
    const after = new LayoutSnapshot('dorm', [item(label, 'chair', 10, 10, 50, 50)]);
    return new HistoryEntry(label, before, after, '', '');
  };
  for (let i = 0; i < 51; i++) {
    manager.push(make(`e${i}`));
  }
  assert.equal(manager.undoSize(), 50);
  assert.equal(manager.canRedo(), false);
  manager.undo();
  assert.equal(manager.canRedo(), true);
  manager.push(make('new'));
  assert.equal(manager.canRedo(), false);
});

function newEngine(templateId = 'dorm', idSource = new FixedIdSource()) {
  const result = EditorEngine.create(templateId, new FixedClock('2026-11-09T02:00:00.000Z'),
    idSource);
  assert.equal(result.ok, true);
  return result.value;
}

await test('unknown template is rejected', () => {
  const result = EditorEngine.create('unknown', new FixedClock('2026-11-09T02:00:00.000Z'),
    new FixedIdSource());
  assert.equal(result.ok, false);
  assert.equal(result.error.code, 'UNKNOWN_TEMPLATE');
});

await test('adding creates independent ids, selects the new item and stacks at center', () => {
  const engine = newEngine();
  engine.add('bed');
  const second = engine.add('desk');
  const view = second.value;
  assert.equal(view.plan.items.length, 2);
  assert.notEqual(view.plan.items[0].id, view.plan.items[1].id);
  assert.equal(view.selectedItemId, view.plan.items[1].id);
  assert.equal(view.plan.items[0].x, 300);
  assert.equal(view.plan.items[0].y, 200);
  assert.equal(view.isDirty, true);
});

await test('moving one instance leaves the other untouched', () => {
  const engine = newEngine();
  engine.add('bed');
  engine.add('desk');
  const firstId = engine.view().plan.items[0].id;
  const secondId = engine.view().plan.items[1].id;
  engine.select(firstId);
  const moved = engine.move(firstId, 120, 80);
  assert.equal(moved.value.plan.items[0].x, 120);
  assert.equal(moved.value.plan.items[0].y, 80);
  assert.equal(moved.value.plan.items[1].id, secondId);
  assert.equal(moved.value.plan.items[1].x, 300);
});

await test('invalid move and transform fail without mutating state', () => {
  const engine = newEngine();
  engine.add('desk');
  const id = engine.view().plan.items[0].id;
  const before = JSON.stringify(engine.view().plan.items);
  const badMove = engine.move(id, Number.NaN, 10);
  assert.equal(badMove.ok, false);
  assert.equal(badMove.error.code, 'INVALID_TRANSFORM');
  const badScale = engine.transform(id, 2.1, 0);
  assert.equal(badScale.ok, false);
  assert.equal(JSON.stringify(engine.view().plan.items), before);
  const badAngle = engine.transform(id, 1, 45);
  assert.equal(badAngle.ok, false);
});

await test('scale buttons clamp to 0.5 and 2.0 and rotation wraps to zero', () => {
  const engine = newEngine();
  engine.add('chair');
  const id = engine.view().plan.items[0].id;
  for (let i = 0; i < 20; i++) {
    engine.scaleBy(id, 0.1);
  }
  assert.equal(engine.view().plan.items[0].scale, 2.0);
  for (let i = 0; i < 30; i++) {
    engine.scaleBy(id, -0.1);
  }
  assert.equal(engine.view().plan.items[0].scale, 0.5);
  engine.rotate(id, 90);
  engine.rotate(id, 90);
  engine.rotate(id, 90);
  const fourth = engine.rotate(id, 90);
  assert.equal(fourth.value.plan.items[0].rotation, 0);
});

await test('delete undo restores id, properties and drawing order', () => {
  const engine = newEngine();
  engine.add('bed');
  engine.add('desk');
  engine.add('plant');
  const before = engine.view().plan.items.map((entry) => entry.id);
  const target = before[1];
  engine.remove(target);
  assert.deepEqual(engine.view().plan.items.map((entry) => entry.id), [before[0], before[2]]);
  const undone = engine.undo();
  assert.deepEqual(undone.value.plan.items.map((entry) => entry.id), before);
  assert.equal(undone.value.plan.items[1].typeId, 'desk');
  engine.redo();
  assert.equal(engine.view().plan.items.length, 2);
});

await test('a new edit after undo clears the redo stack', () => {
  const engine = newEngine();
  engine.add('bed');
  engine.add('desk');
  engine.undo();
  assert.equal(engine.view().canRedo, true);
  engine.add('chair');
  assert.equal(engine.view().canRedo, false);
});

await test('drag is one transaction and cancel restores the start layout', () => {
  const engine = newEngine();
  engine.add('bed');
  const id = engine.view().plan.items[0].id;
  engine.beginDrag(id);
  engine.updateDrag(40, 25);
  assert.equal(engine.view().plan.items[0].x, 340);
  engine.endDrag();
  assert.equal(engine.view().plan.items[0].y, 225);
  engine.undo();
  assert.equal(engine.view().plan.items[0].x, 300);
  assert.equal(engine.view().plan.items[0].y, 200);

  engine.beginDrag(id);
  engine.updateDrag(-50, -30);
  engine.cancelDrag();
  assert.equal(engine.view().plan.items[0].x, 300);
  assert.equal(engine.view().plan.items[0].y, 200);
});

await test('history keeps only the latest 50 effective edits', () => {
  const engine = newEngine();
  for (let i = 0; i < 51; i++) {
    engine.add('chair');
  }
  for (let i = 0; i < 50; i++) {
    engine.undo();
  }
  assert.equal(engine.view().canUndo, false);
  assert.equal(engine.view().plan.items.length, 1);
});

await test('prepareSave trims and validates the name', () => {
  const engine = newEngine();
  engine.add('desk');
  assert.equal(engine.prepareSave('').ok, false);
  assert.equal(engine.prepareSave('   ').ok, false);
  assert.equal(engine.prepareSave('a'.repeat(31)).ok, false);
  const saved = engine.prepareSave('  阅读角  ');
  assert.equal(saved.ok, true);
  assert.equal(saved.value.name, '阅读角');
});

await test('dirty state follows the saved snapshot, including undo after save', () => {
  const engine = newEngine();
  engine.add('bed');
  const prepared = engine.prepareSave('我的宿舍');
  engine.beginSave();
  engine.acceptSave(prepared.value);
  assert.equal(engine.view().isDirty, false);
  assert.equal(engine.view().isSaving, false);
  const id = engine.view().plan.items[0].id;
  engine.move(id, 150, 150);
  assert.equal(engine.view().isDirty, true);
  engine.undo();
  assert.equal(engine.view().isDirty, false);
});

await test('codec round-trips a plan and preserves item properties', () => {
  const plan = planOf('dorm', [
    item('i1', 'bed', 180, 120, 120, 200, 1, 90),
    item('i2', 'plant', 520, 60, 50, 50, 1.2, 0)
  ]);
  const encoded = PlanCodec.encode(plan);
  assert.equal(encoded.ok, true);
  const decoded = PlanCodec.decode(encoded.value);
  assert.equal(decoded.ok, true);
  assert.equal(decoded.value.items[0].rotation, 90);
  assert.equal(decoded.value.items[1].scale, 1.2);
  assert.deepEqual(decoded.value.items.map((i) => i.id), ['i1', 'i2']);
});

await test('codec separates corrupt data, unsupported versions and invalid transforms', () => {
  assert.equal(PlanCodec.decode('{').error.code, 'CORRUPT_DATA');
  const base = planOf('dorm', [item('i1', 'bed', 100, 100, 120, 200, 1, 0)]);
  const encoded = JSON.parse(PlanCodec.encode(base).value);
  const versionTwo = JSON.parse(JSON.stringify(encoded));
  versionTwo.schemaVersion = 2;
  assert.equal(PlanCodec.decode(JSON.stringify(versionTwo)).error.code, 'UNSUPPORTED_VERSION');
  const duplicate = JSON.parse(JSON.stringify(encoded));
  duplicate.items.push(JSON.parse(JSON.stringify(duplicate.items[0])));
  assert.equal(PlanCodec.decode(JSON.stringify(duplicate)).error.code, 'CORRUPT_DATA');
  const badScale = JSON.parse(JSON.stringify(encoded));
  badScale.items[0].scale = 2.5;
  assert.equal(PlanCodec.decode(JSON.stringify(badScale)).error.code, 'CORRUPT_DATA');
  const unknownType = JSON.parse(JSON.stringify(encoded));
  unknownType.items[0].typeId = 'sofa';
  assert.equal(PlanCodec.decode(JSON.stringify(unknownType)).error.code, 'CORRUPT_DATA');
  const badName = JSON.parse(JSON.stringify(encoded));
  badName.name = '';
  assert.equal(PlanCodec.decode(JSON.stringify(badName)).error.code, 'CORRUPT_DATA');
  const badTime = JSON.parse(JSON.stringify(encoded));
  badTime.createdAt = '2026-11-10T02:00:00.000Z';
  assert.equal(PlanCodec.decode(JSON.stringify(badTime)).error.code, 'CORRUPT_DATA');
});

class MemoryStore {
  constructor() {
    this.files = new Map();
    this.failWrites = false;
  }

  async listNames() {
    return [...this.files.keys()];
  }

  async readUtf8(name) {
    if (!this.files.has(name)) {
      throw new Error('missing');
    }
    return this.files.get(name);
  }

  async writeNewUtf8AndFlush(name, text) {
    if (this.failWrites) {
      throw new Error('disk full');
    }
    if (this.files.has(name)) throw new Error('already exists');
    this.files.set(name, text);
  }

  async renameToAbsent(source, target) {
    if (!this.files.has(source) || this.files.has(target)) throw new Error('rename failed');
    this.files.set(target, this.files.get(source));
    this.files.delete(source);
  }

  async removeIfExists(name) {
    this.files.delete(name);
  }
}

class StepClock {
  constructor() {
    this.timestamp = Date.parse('2026-11-09T02:00:00.000Z');
  }

  now() {
    this.timestamp += 1000;
    return new Date(this.timestamp).toISOString();
  }
}

await test('repository saves three plans, allows duplicate names and sorts by update time', async () => {
  const store = new MemoryStore();
  const repository = new PlanRepository(store, new StepClock());
  const sharedIds = new FixedIdSource();
  const madeIds = [];
  for (let i = 0; i < 3; i++) {
    const engine = newEngine(i === 2 ? 'booth' : 'dorm', sharedIds);
    engine.add('chair');
    engine.add('plant');
    const prepared = engine.prepareSave('同名方案');
    const saved = await repository.save(prepared.value);
    assert.equal(saved.ok, true);
    madeIds.push(saved.value.id);
    await new Promise((resolve) => setTimeout(resolve, 2));
  }
  assert.equal(new Set(madeIds).size, 3);
  const listed = await repository.list();
  assert.equal(listed.ok, true);
  assert.equal(listed.value.plans.length, 3);
  assert.deepEqual(listed.value.plans.map((p) => p.plan.id), [...madeIds].reverse());
  assert.equal(listed.value.plans[0].plan.name, '同名方案');
  assert.equal(listed.value.plans[0].plan.items.length, 2);
});

await test('repository isolates corrupt files and keeps valid plans readable', async () => {
  const store = new MemoryStore();
  const repository = new PlanRepository(store, new StepClock());
  const engine = newEngine();
  engine.add('bed');
  const valid = await repository.save(engine.prepareSave('有效方案').value);
  store.files.set('brokenplan.json', '{ not json');
  store.files.set('plan-mismatch.json', PlanCodec.encode(valid.value).value);
  const listed = await repository.list();
  assert.equal(listed.ok, true);
  assert.equal(listed.value.plans.length, 1);
  assert.equal(listed.value.warnings.length, 2);

  const loaded = await repository.load(valid.value.id);
  assert.equal(loaded.ok, true);
  assert.equal(loaded.value.items[0].typeId, 'bed');
  const missing = await repository.load('plan-none');
  assert.equal(missing.error.code, 'PLAN_NOT_FOUND');
});

await test('repository write failure keeps the previous file intact', async () => {
  const store = new MemoryStore();
  const repository = new PlanRepository(store, new StepClock());
  const engine = newEngine();
  engine.add('desk');
  const first = await repository.save(engine.prepareSave('第一版').value);
  const original = store.files.get(`${first.value.id}.json`);
  store.failWrites = true;
  const second = await repository.save(engine.prepareSave('第二版').value);
  assert.equal(second.ok, false);
  assert.equal(second.error.code, 'WRITE_FAILED');
  assert.equal(store.files.get(`${first.value.id}.json`), original);
  store.failWrites = false;
  const retry = await repository.save(engine.prepareSave('第二版').value);
  assert.equal(retry.ok, true);
});

await test('repository reports unsupported versions without overwriting', async () => {
  const store = new MemoryStore();
  const repository = new PlanRepository(store, new StepClock());
  const engine = newEngine();
  engine.add('plant');
  const saved = await repository.save(engine.prepareSave('未来版本').value);
  const json = JSON.parse(store.files.get(`${saved.value.id}.json`));
  json.schemaVersion = 9;
  store.files.set(`${saved.value.id}.json`, JSON.stringify(json));
  const loaded = await repository.load(saved.value.id);
  assert.equal(loaded.ok, false);
  assert.equal(loaded.error.code, 'UNSUPPORTED_VERSION');
});

console.log(`\n${passed} passed, ${failed} failed`);
if (failed > 0) {
  process.exitCode = 1;
}

import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
async function load(file) {
  const module = await import(pathToFileURL(path.join(root, file)).href);
  return module.default ?? module;
}

const { SpacePlan, PlacedItem, LayoutSnapshot, SpaceConstants, EditorViewState } = await load('model/SpacePlan.js');
const { ErrorCode, OperationResult } = await load('model/Errors.js');
const { Validation } = await load('model/Validation.js');
const { TemplateCatalog } = await load('catalog/TemplateCatalog.js');
const { ItemCatalog } = await load('catalog/ItemCatalog.js');
const { FixedClock, FixedIdSource, UniqueIdSource } = await load('platform/Ids.js');
const { PlanCodec } = await load('repository/PlanCodec.js');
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
function plan() {
  return new SpacePlan(1, 'plan-model', '测试方案', 'dorm', [
    new PlacedItem('item-one', 'bed', 300, 200, 120, 200, 1, 0)
  ], '2026-11-09T02:00:00.000Z', '2026-11-09T02:00:00.000Z');
}
function raw() { return JSON.parse(JSON.stringify(plan())); }
function decode(value) { return PlanCodec.decode(JSON.stringify(value)); }

console.log('M-01 shared model tests');
test('catalog values and resource keys match the fixed technical contract', () => {
  assert.deepEqual(TemplateCatalog.list().map(t => [t.id, t.width, t.height, t.backgroundKey]), [
    ['dorm', 600, 400, 'template_dorm'], ['booth', 400, 300, 'template_booth']
  ]);
  assert.deepEqual(ItemCatalog.list().map(i => [i.id, i.baseWidth, i.baseHeight, i.visualKey]), [
    ['bed', 120, 200, 'item_bed'], ['desk', 120, 60, 'item_desk'],
    ['chair', 50, 50, 'item_chair'], ['cabinet', 90, 50, 'item_cabinet'],
    ['display', 100, 45, 'item_display'], ['plant', 50, 50, 'item_plant']
  ]);
});

test('catalog callers cannot mutate subsequent list or find results', () => {
  const templates = TemplateCatalog.list();
  templates[0].width = 1;
  templates.pop();
  TemplateCatalog.find('dorm').name = 'changed';
  ItemCatalog.list()[0].baseHeight = 1;
  ItemCatalog.find('bed').tint = 'changed';
  assert.equal(TemplateCatalog.find('dorm').width, 600);
  assert.equal(TemplateCatalog.find('dorm').name, '宿舍');
  assert.equal(TemplateCatalog.list().length, 2);
  assert.equal(ItemCatalog.find('bed').baseHeight, 200);
  assert.equal(ItemCatalog.find('bed').tint, '#DCCBAB');
  assert.equal(TemplateCatalog.find('unknown'), undefined);
  assert.equal(ItemCatalog.find('unknown'), undefined);
});

test('names count Unicode code points at both permitted limits', () => {
  assert.equal(Validation.isValidName(' 😀 '), true);
  assert.equal(Validation.isValidName('😀'.repeat(SpaceConstants.NAME_MAX)), true);
  assert.equal(Validation.isValidName('😀'.repeat(SpaceConstants.NAME_MAX + 1)), false);
  assert.equal(Validation.isValidName('\t\n '), false);
  assert.equal(Validation.codePointLength('👩‍💻'), 3);
  assert.equal(Validation.codePointLength('e\u0301'), 2);
});

test('numeric validation rejects coercible and nonfinite values', () => {
  for (const value of [undefined, null, '', '1', true, {}, [], NaN, Infinity, -Infinity]) {
    assert.equal(Validation.isFiniteNumber(value), false, String(value));
    assert.equal(Validation.isValidScale(value), false, String(value));
  }
  assert.equal(Validation.isFiniteNumber(0), true);
  assert.equal(Validation.isValidScale(1.2345), true);
  assert.equal(Validation.isValidRotation('90'), false);
});

test('timestamps require a real calendar date and an explicit ISO timezone', () => {
  for (const value of ['2024-02-29T23:59:59Z', '2026-11-09T10:00:00+08:00', '2026-11-09T02:00:00.123Z']) {
    assert.equal(Validation.isValidIsoTime(value), true, value);
  }
  for (const value of ['November 9, 2026', '2026-11-09', '2026-11-09T02:00:00',
    '2026-02-29T00:00:00Z', '2026-04-31T00:00:00Z', '2026-00-09T00:00:00Z',
    '2026-11-09T24:00:00Z', '2026-11-09T02:60:00Z', '2026-11-09T02:00:60Z']) {
    assert.equal(Validation.isValidIsoTime(value), false, value);
  }
});

test('result factories expose the success value or failure error exclusively', () => {
  const success = OperationResult.success(0);
  assert.equal(success.ok, true);
  assert.equal(success.value, 0);
  assert.equal(success.error, undefined);
  for (const code of ['UNKNOWN_TEMPLATE', 'UNKNOWN_ITEM_TYPE', 'ITEM_NOT_FOUND', 'INVALID_TRANSFORM',
    'INVALID_NAME', 'PLAN_NOT_FOUND', 'CORRUPT_DATA', 'UNSUPPORTED_VERSION', 'READ_FAILED', 'WRITE_FAILED']) {
    const failure = OperationResult.failure(ErrorCode[code], 'test');
    assert.equal(failure.ok, false);
    assert.equal(failure.value, undefined);
    assert.equal(failure.error.code, code);
  }
});

test('injected clock and ID sources remain deterministic and IDs reserve loaded data', () => {
  assert.equal(new FixedClock('2026-11-09T02:00:00Z').now(), '2026-11-09T02:00:00Z');
  const source = new UniqueIdSource(new FixedIdSource());
  source.reserve(['plan-1', 'plan-2']);
  assert.equal(source.next('plan'), 'plan-3');
  source.reserve(['item-4']);
  assert.equal(source.next('item'), 'item-5');
  const repeated = new UniqueIdSource({ next: () => 'same' });
  assert.equal(repeated.next('plan'), 'same');
  assert.throws(() => repeated.next('plan'), /唯一 ID/);
});

test('plans and layout snapshots deep copy instances and keep persisted fields', () => {
  const source = plan();
  const copy = source.clone();
  const snapshot = new LayoutSnapshot(source.templateId, source.items);
  const snapshotCopy = snapshot.clone();
  copy.items[0].x = 10;
  snapshot.items[0].rotation = 90;
  snapshotCopy.items.push(source.items[0].clone());
  assert.equal(source.items[0].x, 300);
  assert.equal(source.items[0].rotation, 0);
  assert.equal(snapshot.items.length, 1);
  assert.equal(snapshotCopy.items[0].rotation, 0);
  assert.equal(copy.createdAt, source.createdAt);
  assert.equal(EditorViewState.empty().isDragging, false);
});

test('codec rejects primitive roots and all missing required plan fields', () => {
  for (const value of [null, false, 0, 'text', [], {}]) {
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA);
  }
  for (const field of Object.keys(raw())) {
    const value = raw();
    delete value[field];
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA, field);
  }
});

test('codec checks unsupported version before other invalid fields', () => {
  const value = { schemaVersion: 99 };
  assert.equal(decode(value).error.code, ErrorCode.UNSUPPORTED_VERSION);
  assert.equal(PlanCodec.encode(value).error.code, ErrorCode.UNSUPPORTED_VERSION);
  assert.equal(decode({ schemaVersion: '1' }).error.code, ErrorCode.CORRUPT_DATA);
});

test('codec rejects malformed item records and values without numeric coercion', () => {
  for (const replacement of [null, [], true, 'bed', {}]) {
    const value = raw();
    value.items = [replacement];
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA);
  }
  for (const [field, replacement] of [
    ['x', '300'], ['y', null], ['baseWidth', true], ['baseHeight', -1],
    ['scale', '1'], ['scale', 0.49], ['rotation', 45], ['typeId', 'sofa'],
    ['id', ''], ['id', '../escape']
  ]) {
    const value = raw();
    value.items[0][field] = replacement;
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA, `${field}: ${replacement}`);
  }
  const duplicate = raw();
  duplicate.items.push({ ...duplicate.items[0] });
  assert.equal(decode(duplicate).error.code, ErrorCode.CORRUPT_DATA);
});

test('codec validates centers while retaining legal edge overflow and conflicts', () => {
  for (const [x, y] of [[-0.001, 0], [600.001, 0], [0, -0.001], [0, 400.001]]) {
    const value = raw();
    Object.assign(value.items[0], { x, y });
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA);
  }
  const value = raw();
  Object.assign(value.items[0], { x: 0, y: 400, baseWidth: 137, baseHeight: 211, scale: 1.2345, rotation: 270 });
  value.items.push({ ...value.items[0], id: 'overlap' });
  const decoded = decode(value);
  assert.equal(decoded.ok, true);
  assert.deepEqual(decoded.value.items.map(i => i.id), ['item-one', 'overlap']);
  assert.equal(decoded.value.items[0].baseWidth, 137);
  assert.equal(decoded.value.items[0].scale, 1.2345);
});

test('codec rejects dimensions whose scaled footprints overflow', () => {
  const value = raw();
  value.items[0].baseWidth = Number.MAX_VALUE;
  value.items[0].scale = 2;
  assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA);
  assert.equal(PlanCodec.encode(value).error.code, ErrorCode.CORRUPT_DATA);
});

test('codec checks encode inputs and discards unknown fields without traversing them', () => {
  for (const bad of [NaN, Infinity, -Infinity, undefined, '300']) {
    const value = plan();
    value.items[0].x = bad;
    assert.equal(PlanCodec.encode(value).error.code, ErrorCode.CORRUPT_DATA);
  }
  const value = plan();
  value.name = '  😀空间  ';
  value.extra = value;
  value.items[0].extra = value;
  const encoded = PlanCodec.encode(value);
  assert.equal(encoded.ok, true);
  const stored = JSON.parse(encoded.value);
  assert.equal(stored.name, '😀空间');
  assert.equal(Object.hasOwn(stored, 'extra'), false);
  assert.equal(Object.hasOwn(stored.items[0], 'extra'), false);
  assert.equal(value.name, '  😀空间  ');
  value.name = ' ';
  assert.equal(PlanCodec.encode(value).error.code, ErrorCode.INVALID_NAME);
});

test('codec validates plan IDs and chronological timestamps', () => {
  for (const id of ['', 'a'.repeat(65), '../escape', '中文', 'has space']) {
    const value = raw();
    value.id = id;
    assert.equal(decode(value).error.code, ErrorCode.CORRUPT_DATA);
  }
  const valid = raw();
  valid.id = 'a'.repeat(64);
  assert.equal(decode(valid).ok, true);
  valid.updatedAt = '2026-11-09T09:59:59+08:00';
  assert.equal(decode(valid).error.code, ErrorCode.CORRUPT_DATA);
  valid.updatedAt = '2026-11-09T10:00:00+08:00';
  assert.equal(decode(valid).ok, true);
});

console.log(`\nM-01: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

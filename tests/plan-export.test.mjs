import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
const require = createRequire(import.meta.url);
const { PlacedItem, SpacePlan } = require(path.join(root, 'model/SpacePlan.js'));
const { ErrorCode } = require(path.join(root, 'model/Errors.js'));
const { Validation } = require(path.join(root, 'model/Validation.js'));
const { PlanExporter, PlanExportFormat } = require(path.join(root, 'repository/PlanExporter.js'));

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

const plan = (id = 'plan-a', name = '宿舍方案A') => new SpacePlan(1, id, name, 'dorm',
  [new PlacedItem('i1', 'bed', 100, 100, 120, 200, 1, 0)],
  '2026-12-16T02:00:00.000Z', '2026-12-16T02:30:00.000Z');

console.log('\nM-09 plan export tests');

test('normal: export then import round-trips the same layout', () => {
  const exported = PlanExporter.export(plan());
  assert.equal(exported.ok, true);
  const text = exported.value;
  assert.equal(text.startsWith('SPACE-PLAN/1 '), true);
  const imported = PlanExporter.import(text, []);
  assert.equal(imported.ok, true);
  assert.equal(imported.value.id, 'plan-a');
  assert.equal(imported.value.name, '宿舍方案A');
  assert.equal(imported.value.items.length, 1);
  assert.deepEqual([imported.value.items[0].x, imported.value.items[0].typeId], [100, 'bed']);
});

test('normal: an id that is already taken is renamed instead of overwriting', () => {
  const text = PlanExporter.export(plan()).value;
  const imported = PlanExporter.import(text, ['plan-a']);
  assert.equal(imported.ok, true);
  assert.equal(imported.value.id, 'plan-a-c1');
  assert.equal(imported.value.name, '宿舍方案A');
  assert.equal(Validation.isValidPlanId(imported.value.id), true);
});

test('boundary: a 64 character id with a collision stays inside the id limit', () => {
  const longId = 'p'.repeat(PlanExportFormat.ID_MAX);
  const text = PlanExporter.export(plan(longId)).value;
  const imported = PlanExporter.import(text, [longId, longId.substring(0, 61) + '-c1']);
  assert.equal(imported.ok, true);
  assert.equal(imported.value.id.length <= PlanExportFormat.ID_MAX, true);
  assert.equal(imported.value.id.endsWith('-c2'), true);
  assert.equal(Validation.isValidPlanId(imported.value.id), true);
});

test('exception: a single changed character fails the checksum', () => {
  const text = PlanExporter.export(plan()).value;
  const tampered = text.replace('宿舍方案A', '宿舍方案B');
  const imported = PlanExporter.import(tampered, []);
  assert.equal(imported.ok, false);
  assert.equal(imported.error.code, ErrorCode.CORRUPT_DATA);
  assert.match(imported.error.message, /校验和/);
});

test('exception: empty text, missing header and wrong prefix are rejected separately', () => {
  const empty = PlanExporter.import('', []);
  assert.equal(empty.error.code, ErrorCode.CORRUPT_DATA);

  const noHeader = PlanExporter.import('{"schemaVersion":1}', []);
  assert.equal(noHeader.error.code, ErrorCode.CORRUPT_DATA);
  assert.match(noHeader.error.message, /缺少头部/);

  const wrongApp = PlanExporter.import('OTHER-APP/1 00000000\n{}', []);
  assert.equal(wrongApp.error.code, ErrorCode.CORRUPT_DATA);
  assert.match(wrongApp.error.message, /不是本应用/);
});

test('exception: a newer export version is rejected instead of half-parsed', () => {
  const text = PlanExporter.export(plan()).value;
  const newer = text.replace('SPACE-PLAN/1', 'SPACE-PLAN/2');
  const imported = PlanExporter.import(newer, []);
  assert.equal(imported.ok, false);
  assert.equal(imported.error.code, ErrorCode.UNSUPPORTED_VERSION);
});

test('exception: an invalid plan never produces half-baked export text', () => {
  const tooLong = new SpacePlan(1, 'plan-x', 'n'.repeat(40), 'dorm', [],
    '2026-12-16T02:00:00.000Z', '2026-12-16T02:30:00.000Z');
  const exported = PlanExporter.export(tooLong);
  assert.equal(exported.ok, false);
  assert.equal(exported.value, undefined);
  assert.equal(exported.error.code, ErrorCode.INVALID_NAME);
});

console.log(`\nM-09: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

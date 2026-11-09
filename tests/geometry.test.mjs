import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
const require = createRequire(import.meta.url);
const { PlacedItem, SpacePlan, ConflictKind } = require(path.join(root, 'model/SpacePlan.js'));
const { TemplateCatalog } = require(path.join(root, 'catalog/TemplateCatalog.js'));
const { Geometry, Rect } = require(path.join(root, 'domain/Geometry.js'));
const { LayoutValidator } = require(path.join(root, 'domain/LayoutValidator.js'));
const { EditorEngine } = require(path.join(root, 'domain/EditorEngine.js'));
const { FixedClock, FixedIdSource } = require(path.join(root, 'platform/Ids.js'));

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

const dorm = TemplateCatalog.find('dorm');
const chair = (id, x = 300, y = 200) => new PlacedItem(id, 'chair', x, y, 50, 50, 1, 0);
const plain = (conflicts) => conflicts.map(({ kind, itemIds }) => ({ kind, itemIds: [...itemIds] }));

console.log('\nM-04 geometry and conflict tests');

test('four right-angle footprints use both scale endpoints without changing the item', () => {
  for (const rotation of [0, 90, 180, 270]) {
    for (const scale of [0.5, 2]) {
      const item = Object.freeze(new PlacedItem('bed', 'bed', 200, 150, 120, 200, scale, rotation));
      const rect = Geometry.itemRect(item);
      const width = (rotation === 90 || rotation === 270 ? 200 : 120) * scale;
      const height = (rotation === 90 || rotation === 270 ? 120 : 200) * scale;
      assert.deepEqual([rect.x, rect.y, rect.right, rect.bottom],
        [200 - width / 2, 150 - height / 2, 200 + width / 2, 150 + height / 2]);
      assert.equal(rect.centerX, item.x);
      assert.equal(rect.centerY, item.y);
    }
  }
});

test('hit testing includes every edge and corner and selects the last painted instance', () => {
  const lower = chair('lower');
  const upper = chair('upper');
  const items = Object.freeze([Object.freeze(lower), Object.freeze(upper)]);
  for (const x of [275, 300, 325]) {
    for (const y of [175, 200, 225]) {
      assert.equal(Geometry.hitTest(items, x, y), upper);
    }
  }
  for (const [x, y] of [[274.999, 200], [325.001, 200], [300, 174.999], [300, 225.001]]) {
    assert.equal(Geometry.hitTest(items, x, y), undefined);
  }
  assert.equal(Geometry.hitTest([], 300, 200), undefined);
});

test('center clamping reaches all four boundaries while keeping overflow visible', () => {
  for (const [x, y, expectedX, expectedY] of [
    [-100, -100, 0, 0], [900, -100, 600, 0],
    [-100, 900, 0, 400], [900, 900, 600, 400], [123, 234, 123, 234]
  ]) {
    const point = Geometry.clampCenter(dorm, x, y);
    assert.deepEqual([point.x, point.y], [expectedX, expectedY]);
    const conflicts = LayoutValidator.check(dorm, [chair('c', point.x, point.y)]);
    assert.equal(LayoutValidator.outOfBoundsCount(conflicts), expectedX === 123 ? 0 : 1);
  }
});

test('all four template edges accept touching and tolerance-inside footprints', () => {
  const edges = [
    [25, 200, -1, 0], [575, 200, 1, 0],
    [300, 25, 0, -1], [300, 375, 0, 1]
  ];
  for (const [x, y, dx, dy] of edges) {
    for (const overflow of [0, 0.0005]) {
      assert.deepEqual(LayoutValidator.check(dorm, [chair('c', x + dx * overflow, y + dy * overflow)]), []);
    }
    const conflicts = LayoutValidator.check(dorm, [chair('c', x + dx * 0.0015, y + dy * 0.0015)]);
    assert.deepEqual(plain(conflicts), [{ kind: ConflictKind.OUT_OF_BOUNDS, itemIds: ['c'] }]);
  }
});

test('one instance overflowing several edges produces one warning and no self-overlap', () => {
  const oversized = new PlacedItem('large', 'bed', 0, 0, 120, 200, 2, 90);
  const conflicts = LayoutValidator.check(dorm, [oversized]);
  assert.deepEqual(plain(conflicts), [{ kind: ConflictKind.OUT_OF_BOUNDS, itemIds: ['large'] }]);
  assert.equal(LayoutValidator.outOfBoundsCount(conflicts), 1);
  assert.equal(LayoutValidator.overlapCount(conflicts), 0);
  assert.deepEqual(LayoutValidator.check(dorm, []), []);
});

test('intersection area handles disjoint boxes, edge contact, threshold and full containment', () => {
  const a = new Rect(0, 0, 10, 10);
  for (const [b, area] of [
    [new Rect(20, 0, 10, 10), 0],
    [new Rect(0, 20, 10, 10), 0],
    [new Rect(10, 0, 10, 10), 0],
    [new Rect(10, 10, 10, 10), 0],
    [new Rect(9, 9, 10, 10), 1],
    [new Rect(8, 8, 10, 10), 4],
    [new Rect(2, 2, 3, 4), 12]
  ]) {
    assert.equal(Geometry.overlapArea(a, b), area);
    assert.equal(Geometry.overlapArea(b, a), area);
  }
});

test('overlap requires area strictly above one and detects full containment', () => {
  assert.equal(LayoutValidator.overlapCount(LayoutValidator.check(dorm,
    [chair('a', 100, 100), chair('b', 149, 149)])), 0);
  assert.equal(LayoutValidator.overlapCount(LayoutValidator.check(dorm,
    [chair('a', 100, 100), chair('b', 148.9, 149)])), 1);
  const bed = new PlacedItem('bed', 'bed', 300, 200, 120, 200, 1, 90);
  assert.equal(LayoutValidator.overlapCount(LayoutValidator.check(dorm, [bed, chair('inside')])), 1);
});

test('conflicts and pair IDs are canonical for every painting-order permutation', () => {
  const items = [chair('z', 0, 0), chair('a', 0, 0), chair('a-1', 0, 0)];
  const expected = [
    { kind: ConflictKind.OUT_OF_BOUNDS, itemIds: ['a'] },
    { kind: ConflictKind.OUT_OF_BOUNDS, itemIds: ['a-1'] },
    { kind: ConflictKind.OUT_OF_BOUNDS, itemIds: ['z'] },
    { kind: ConflictKind.OVERLAP, itemIds: ['a', 'a-1'] },
    { kind: ConflictKind.OVERLAP, itemIds: ['a', 'z'] },
    { kind: ConflictKind.OVERLAP, itemIds: ['a-1', 'z'] }
  ];
  for (const [a, b, c] of [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]) {
    assert.deepEqual(plain(LayoutValidator.check(dorm, [items[a], items[b], items[c]])), expected);
  }
});

test('validation neither changes inputs nor shares mutable warnings between calls', () => {
  const template = Object.freeze(TemplateCatalog.find('dorm'));
  const items = Object.freeze([Object.freeze(chair('z', 0, 0)), Object.freeze(chair('a', 0, 0))]);
  const before = JSON.stringify({ template, items });
  const first = LayoutValidator.check(template, items);
  const expected = plain(first);
  first[0].itemIds.push('unrelated');
  first[0].kind = 'changed';
  assert.deepEqual(plain(LayoutValidator.check(template, items)), expected);
  assert.equal(JSON.stringify({ template, items }), before);
});

test('30 coincident instances produce 435 unique overlap pairs and per-item queries', () => {
  const items = Array.from({ length: 30 }, (_, i) => chair(`chair-${i}`));
  const conflicts = LayoutValidator.check(dorm, items);
  assert.equal(LayoutValidator.overlapCount(conflicts), 435);
  assert.equal(LayoutValidator.outOfBoundsCount(conflicts), 0);
  assert.equal(new Set(conflicts.map((entry) => entry.itemIds.join('|'))).size, 435);
  assert.equal(LayoutValidator.itemsInConflict(conflicts, 'chair-0').length, 29);
  assert.deepEqual(LayoutValidator.itemsInConflict(conflicts, 'absent'), []);
});

test('drag, final release, transform, delete and history restoration recalculate current conflicts', () => {
  const result = EditorEngine.create('dorm', new FixedClock('2026-11-09T02:00:00.000Z'), new FixedIdSource());
  assert.equal(result.ok, true);
  const engine = result.value;
  const verify = () => {
    const view = engine.view();
    assert.deepEqual(plain(view.conflicts), plain(LayoutValidator.check(dorm, view.plan.items)));
    return view;
  };
  engine.add('bed');
  engine.add('chair');
  const bedId = engine.currentPlan().items[0].id;
  const chairId = engine.currentPlan().items[1].id;
  assert.equal(LayoutValidator.overlapCount(verify().conflicts), 1);
  engine.beginDrag(chairId);
  engine.updateDrag(-300, -200);
  assert.equal(LayoutValidator.outOfBoundsCount(verify().conflicts), 1);
  engine.updateDrag(250, 150);
  assert.deepEqual(verify().conflicts, []);
  engine.endDrag();
  assert.deepEqual(verify().conflicts, []);
  engine.undo();
  assert.equal(LayoutValidator.overlapCount(verify().conflicts), 1);
  engine.move(bedId, 70, 100);
  assert.deepEqual(verify().conflicts, []);
  engine.transform(bedId, 2, 90);
  assert.equal(LayoutValidator.outOfBoundsCount(verify().conflicts), 1);
  engine.remove(bedId);
  assert.deepEqual(verify().conflicts, []);
  engine.undo();
  assert.equal(LayoutValidator.outOfBoundsCount(verify().conflicts), 1);
  engine.redo();
  assert.deepEqual(verify().conflicts, []);
});

test('opening a saved layout derives conflicts again without storing conflict caches', () => {
  const plan = new SpacePlan(1, 'loaded-plan', '带提示方案', 'dorm',
    [chair('z', 0, 0), chair('a', 0, 0)], '2026-11-09T02:00:00.000Z', '2026-11-09T02:00:00.000Z');
  const opened = EditorEngine.open(plan, new FixedClock('2026-11-09T02:00:00.000Z'), new FixedIdSource());
  assert.equal(opened.ok, true);
  assert.deepEqual(plain(opened.value.view().conflicts), plain(LayoutValidator.check(dorm, plan.items)));
  assert.equal(LayoutValidator.outOfBoundsCount(opened.value.view().conflicts), 2);
  assert.equal(LayoutValidator.overlapCount(opened.value.view().conflicts), 1);
  assert.equal(opened.value.view().isDirty, false);
});

console.log(`\nM-04: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

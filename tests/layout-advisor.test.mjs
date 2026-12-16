import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
const require = createRequire(import.meta.url);
const { PlacedItem, SpaceTemplate, Conflict, ConflictKind } = require(path.join(root, 'model/SpacePlan.js'));
const { TemplateCatalog } = require(path.join(root, 'catalog/TemplateCatalog.js'));
const { Geometry } = require(path.join(root, 'domain/Geometry.js'));
const { LayoutValidator } = require(path.join(root, 'domain/LayoutValidator.js'));
const {
  LayoutAdvisor, LayoutMetrics, LayoutAdvice, AdvisorThresholds, AdvisorLevel,
} = require(path.join(root, 'domain/LayoutAdvisor.js'));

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
const bed = (id, x, y) => new PlacedItem(id, 'bed', x, y, 120, 200, 1, 0);
const desk = (id, x, y) => new PlacedItem(id, 'desk', x, y, 120, 60, 1, 0);
const chair = (id, x, y) => new PlacedItem(id, 'chair', x, y, 50, 50, 1, 0);

console.log('\nM-08 layout advisor tests');

test('normal: empty plan scores zero and asks for the first item', () => {
  const advice = LayoutAdvisor.evaluate(dorm, [], []);
  assert.equal(advice.metrics.itemCount, 0);
  assert.equal(advice.metrics.coveredRatio, 0);
  assert.equal(advice.score, 0);
  assert.equal(advice.level, AdvisorLevel.CRITICAL);
  assert.match(advice.messages[0], /还没有摆放物件/);
});

test('normal: a tidy dorm layout with wall contact scores as good', () => {
  const items = [bed('b1', 61, 101), desk('d1', 540, 330)];
  const conflicts = LayoutValidator.check(dorm, items);
  assert.deepEqual(conflicts, []);
  const advice = LayoutAdvisor.evaluate(dorm, items, conflicts);
  assert.equal(advice.level, AdvisorLevel.GOOD);
  assert.equal(advice.score, 100);
  assert.equal(advice.metrics.edgeCount, 2);
  assert.equal(advice.metrics.tightPairCount, 0);
  assert.equal(advice.messages.length, 1);
});

test('boundary: coverage acceptance is inclusive at both thresholds', () => {
  const at = (ratio) => new LayoutMetrics(1, ratio, 0, 0, 1, 0);
  assert.equal(LayoutAdvisor.isCoverageAcceptable(at(AdvisorThresholds.COVER_MIN)), true);
  assert.equal(LayoutAdvisor.isCoverageAcceptable(at(AdvisorThresholds.COVER_MAX)), true);
  assert.equal(LayoutAdvisor.isCoverageAcceptable(at(0.0999)), false);
  assert.equal(LayoutAdvisor.isCoverageAcceptable(at(0.6501)), false);
});

test('boundary: a gap of exactly TIGHT_GAP is not counted as crowded', () => {
  const justOver = [chair('a1', 200, 200), chair('a2', 225 + AdvisorThresholds.TIGHT_GAP + 25, 200)];
  const exact = LayoutAdvisor.metrics(dorm, justOver);
  assert.equal(exact.tightPairCount, 0);

  const justUnder = [chair('b1', 200, 200), chair('b2', 225 + AdvisorThresholds.TIGHT_GAP - 1 + 25, 200)];
  const tight = LayoutAdvisor.metrics(dorm, justUnder);
  assert.equal(tight.tightPairCount, 1);
});

test('exception: a zero-sized template never produces a NaN ratio', () => {
  const zero = new SpaceTemplate('none', '零空间', 0, 0, 'template_none', '');
  const advice = LayoutAdvisor.evaluate(zero, [chair('c1', 0, 0)], []);
  assert.equal(advice.metrics.coveredRatio, 0);
  assert.equal(Number.isFinite(advice.score), true);
  assert.equal(LayoutAdvisor.isCoverageAcceptable(advice.metrics), false);
});

test('exception: out-of-bounds and overlap conflicts lower the score with reasons', () => {
  const outside = chair('out', 0, 0);
  const overlapped = [chair('o1', 300, 200), chair('o2', 300, 200)];
  const conflicts = [
    new Conflict(ConflictKind.OUT_OF_BOUNDS, ['out']),
    new Conflict(ConflictKind.OVERLAP, ['o1', 'o2']),
  ];
  const advice = LayoutAdvisor.evaluate(dorm, [outside, ...overlapped], conflicts);
  assert.equal(advice.metrics.outOfBoundsCount, 1);
  assert.equal(advice.metrics.overlapCount, 1);
  assert.equal(advice.score, 72);
  assert.equal(advice.level, AdvisorLevel.WARNING);
  assert.match(advice.messages[0], /超出空间边界/);
  assert.match(advice.messages[1], /明显重叠/);
  assert.equal(advice.metrics.coveredRatio < AdvisorThresholds.COVER_MIN, true);
  assert.match(advice.messages[2], /空间还很空/);
});

test('exception: a missing conflict list still yields a usable advice object', () => {
  const advice = LayoutAdvisor.evaluate(dorm, [bed('k1', 200, 150)], []);
  assert.equal(advice.metrics.overlapCount, 0);
  assert.equal(advice.metrics.outOfBoundsCount, 0);
  assert.equal(LayoutAdvice.levelOf(advice.score), advice.level);
  assert.equal(Geometry.itemRect(bed('k1', 200, 150)).centerX, 200);
});

console.log(`\nM-08: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

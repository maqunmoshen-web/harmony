import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run canvas tests through tests/run-domain-tests.mjs');
const { PlacedItem, SpacePlan, Conflict, ConflictKind } = require(path.join(root, 'model/SpacePlan.js'));
const { TemplateCatalog } = require(path.join(root, 'catalog/TemplateCatalog.js'));
const { Viewport } = require(path.join(root, 'domain/Geometry.js'));
const { InputAdapter } = require(path.join(root, 'render/InputAdapter.js'));
const { FrameScheduler } = require(path.join(root, 'platform/FrameScheduler.js'));
const { SceneRenderer } = require(path.join(root, 'render/SceneRenderer.js'));
const { PreviewRenderer } = require(path.join(root, 'render/PreviewRenderer.js'));
const { SceneColors } = require(path.join(root, 'theme/Tokens.js'));

let passed = 0;
let failed = 0;
async function test(name, callback) {
  try {
    await callback();
    passed++;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed++;
    console.error(`FAIL  ${name}\n      ${error.stack}`);
  }
}

const template = TemplateCatalog.find('dorm');
const viewport = () => Viewport.fit(template, 340, 260, 20);
const chair = () => new PlacedItem('chair', 'chair', 120, 80, 50, 50, 1, 0);

await test('viewport rejects non-finite dimensions and unavailable layout', () => {
  for (const [width, height, padding] of [
    [40, 260, 20], [340, 40, 20], [0, 0, 20],
    [Infinity, 260, 20], [340, Infinity, 20], [NaN, 260, 20],
    [340, 260, -1], [340, 260, NaN], [340, 260, Infinity]
  ]) {
    assert.equal(Viewport.fit(template, width, height, padding).valid, false,
      `invalid viewport: ${width}, ${height}, ${padding}`);
  }
  for (const [width, height] of [[0, 400], [600, 0], [NaN, 400], [600, Infinity]]) {
    assert.equal(Viewport.fit({ ...template, width, height }, 340, 260, 20).valid, false);
  }
});

await test('input uses local vp and picks the last painted rotated footprint', () => {
  const input = new InputAdapter();
  const bed = new PlacedItem('bed', 'bed', 120, 80, 120, 200, 1, 90);
  input.pointerDown([chair(), bed], viewport(), 80, 70);
  assert.equal(input.consumeTap(), 'bed');
  input.pointerDown([chair(), bed], viewport(), 120, 70);
  assert.equal(input.beginPan(), 'bed'); // x=200 is inside the rotated width 200.
  const delta = input.cumulativeDelta(25, -10);
  assert.deepEqual([delta.x, delta.y], [50, -20]);
});

await test('drag freezes scale and reads cumulative offsets without accumulating them', () => {
  const input = new InputAdapter();
  const fit = viewport();
  input.pointerDown([chair()], fit, 80, 70);
  assert.equal(input.beginPan(), 'chair');
  fit.scale = 0.25; // Resizing is canceled by the component; this cannot alter an in-flight scale.
  assert.equal(input.cumulativeDelta(10, 0).x, 20);
  assert.equal(input.cumulativeDelta(25, -10).x, 50);
  assert.equal(input.cumulativeDelta(25, -10).y, -20);
  assert.equal(input.endPan(), true);
  assert.equal(input.consumeTap(), undefined);
  assert.equal(input.cumulativeDelta(100, 100), undefined);
});

await test('pan uses its down candidate even after the pointer leaves a small item', () => {
  const input = new InputAdapter();
  input.pointerDown([chair()], viewport(), 80, 70);
  assert.equal(input.beginPan(), 'chair');
  assert.equal(input.cumulativeDelta(100, 80).x, 200);
  assert.equal(input.beginPan(), undefined); // Duplicate recognition cannot start a new transaction.
  assert.equal(input.endPan(), true);
});

await test('invalid canvas input never starts a drag or clears a selection', () => {
  const input = new InputAdapter();
  const invalid = Viewport.fit(template, 20, 20, 20);
  for (const [fit, x, y] of [
    [invalid, 0, 0], [viewport(), -1, 70], [viewport(), 341, 70],
    [viewport(), 80, -1], [viewport(), 80, 261], [viewport(), NaN, 70]
  ]) {
    input.pointerDown([chair()], fit, x, y);
    assert.equal(input.beginPan(), undefined);
    assert.equal(input.consumeTap(), undefined);
  }
});

await test('blank tap clears selection while a blank pan and canceled events do not click', () => {
  const input = new InputAdapter();
  input.pointerDown([chair()], viewport(), 300, 200);
  assert.equal(input.consumeTap(), '');
  assert.equal(input.consumeTap(), undefined);
  input.pointerDown([chair()], viewport(), 300, 200);
  assert.equal(input.beginPan(), undefined);
  assert.equal(input.consumeTap(), undefined);
  input.pointerDown([chair()], viewport(), 80, 70);
  assert.equal(input.beginPan(), 'chair');
  assert.equal(input.cancel(), true);
  assert.equal(input.cancel(), false);
  assert.equal(input.consumeTap(), undefined);
  assert.equal(input.endPan(), false);
  input.pointerDown([chair()], viewport(), 80, 70);
  assert.equal(input.consumeTap(), 'chair'); // The next gesture starts cleanly.
});

await test('non-finite offsets cannot reach the editor domain', () => {
  const input = new InputAdapter();
  input.pointerDown([chair()], viewport(), 80, 70);
  input.beginPan();
  assert.equal(input.cumulativeDelta(NaN, 0), undefined);
  assert.equal(input.cumulativeDelta(0, Infinity), undefined);
});

class ManualTimer {
  sequence = 0;
  pending = new Map();
  canceled = [];
  schedule(callback, delay) {
    assert.equal(delay, 16);
    this.pending.set(++this.sequence, callback);
    return this.sequence;
  }
  cancel(handle) {
    this.canceled.push(handle);
    this.pending.delete(handle);
  }
  advance() {
    const callbacks = [...this.pending.values()];
    this.pending.clear();
    callbacks.forEach((callback) => callback());
  }
}

await test('frame scheduler draws only the newest request once and has no idle loop', () => {
  const timer = new ManualTimer();
  const scheduler = new FrameScheduler(timer);
  const drawn = [];
  scheduler.request(() => drawn.push('old'));
  scheduler.request(() => drawn.push('new'));
  assert.equal(timer.pending.size, 1);
  timer.advance();
  assert.deepEqual(drawn, ['new']);
  assert.equal(timer.pending.size, 0);
  scheduler.request(() => drawn.push('next'));
  timer.advance();
  assert.deepEqual(drawn, ['new', 'next']);
});

await test('hidden and disposed canvases cancel pending work and ignore stale callbacks', () => {
  const timer = new ManualTimer();
  const scheduler = new FrameScheduler(timer);
  const drawn = [];
  scheduler.request(() => drawn.push('hidden'));
  const alreadyQueued = [...timer.pending.values()][0];
  scheduler.setActive(false);
  scheduler.request(() => drawn.push('ignored'));
  assert.equal(timer.pending.size, 0);
  scheduler.setActive(true);
  scheduler.request(() => drawn.push('visible'));
  alreadyQueued(); // The old callback cannot consume the next page's pending request.
  assert.equal(timer.pending.size, 1);
  timer.advance();
  assert.deepEqual(drawn, ['visible']);
  scheduler.request(() => drawn.push('disposed'));
  scheduler.dispose();
  scheduler.setActive(true);
  scheduler.request(() => drawn.push('after dispose'));
  timer.advance();
  assert.deepEqual(drawn, ['visible']);
});

class RecordingContext {
  calls = [];
  stack = [];
  fillStyle = '';
  strokeStyle = '';
  lineWidth = 0;
  globalAlpha = 1;
  record(name, ...args) { this.calls.push({ name, args, stroke: this.strokeStyle, fill: this.fillStyle,
    lineWidth: this.lineWidth }); }
  save() {
    this.stack.push({ fillStyle: this.fillStyle, strokeStyle: this.strokeStyle,
      lineWidth: this.lineWidth, globalAlpha: this.globalAlpha });
    this.record('save');
  }
  restore() { Object.assign(this, this.stack.pop()); this.record('restore'); }
}
for (const method of ['setTransform', 'clearRect', 'setLineDash', 'translate', 'scale',
  'rotate', 'beginPath', 'rect', 'clip', 'fill', 'stroke', 'moveTo', 'lineTo', 'arcTo',
  'arc', 'closePath', 'fillRect']) {
  RecordingContext.prototype[method] = function (...args) { this.record(method, ...args); };
}
function scene() {
  return new SpacePlan(1, 'plan', '布置', 'dorm', [
    new PlacedItem('a', 'bed', 0, 60, 120, 200, 1.2, 90),
    new PlacedItem('b', 'chair', 120, 80, 50, 50, 1, 0)
  ], '2026-11-09T00:00:00.000Z', '2026-11-09T00:00:00.000Z');
}

await test('scene resets every frame and restores transforms without clipping overflowing furniture', () => {
  const context = new RecordingContext();
  const plan = scene();
  const original = JSON.stringify(plan);
  SceneRenderer.draw(context, plan, template, viewport(), 'a',
    [new Conflict(ConflictKind.OUT_OF_BOUNDS, ['a'])], false);
  assert.deepEqual(context.calls[0], { name: 'setTransform', args: [1, 0, 0, 1, 0, 0],
    fill: '', stroke: '', lineWidth: 0 });
  assert.equal(context.stack.length, 0);
  const transforms = context.calls.filter((call) => call.name === 'translate');
  assert.deepEqual(transforms.map((call) => call.args), [[20, 30], [0, 60], [120, 80]]);
  assert.deepEqual(context.calls.filter((call) => call.name === 'rotate').map((call) => call.args),
    [[Math.PI / 2], [0]]);
  const clipIndex = context.calls.findIndex((call) => call.name === 'clip');
  const restoreIndex = context.calls.findIndex((call, index) => index > clipIndex && call.name === 'restore');
  const itemIndex = context.calls.findIndex((call) => call.name === 'translate' && call.args[0] === 0);
  assert.ok(restoreIndex > clipIndex && itemIndex > restoreIndex); // Only the background grid is clipped.
  assert.equal(context.calls.slice(restoreIndex + 1).some((call) => call.name === 'clip'), false);
  const conflictIndex = context.calls.findIndex((call) => call.name === 'stroke' && call.stroke === SceneColors.conflict);
  const selectionIndex = context.calls.findIndex((call) => call.name === 'stroke' && call.stroke === SceneColors.selection);
  assert.ok(conflictIndex > itemIndex && selectionIndex > conflictIndex);
  assert.equal(context.calls[selectionIndex].lineWidth, 1.8 / viewport().scale);
  assert.equal(JSON.stringify(plan), original);
  const end = context.calls.length;
  SceneRenderer.draw(context, plan, template, viewport(), '', [], false);
  assert.equal(context.calls[end].name, 'setTransform');
});

await test('preview reuses item drawing order without selection or conflict decorations', () => {
  const editor = new RecordingContext();
  const preview = new RecordingContext();
  const plan = scene();
  SceneRenderer.draw(editor, plan, template, viewport(), 'a',
    [new Conflict(ConflictKind.OUT_OF_BOUNDS, ['a'])], false);
  const before = JSON.stringify(plan);
  PreviewRenderer.draw(preview, plan, template, viewport());
  const itemTranslations = (context) => context.calls.filter((call) => call.name === 'translate').map((call) => call.args);
  assert.deepEqual(itemTranslations(preview), itemTranslations(editor));
  assert.deepEqual(preview.calls.filter((call) => call.name === 'rotate').map((call) => call.args), [[Math.PI / 2], [0]]);
  assert.equal(preview.calls.some((call) => call.stroke === SceneColors.selection || call.stroke === SceneColors.conflict), false);
  assert.equal(preview.stack.length, 0);
  assert.equal(JSON.stringify(plan), before);
});

await test('invalid viewport clears a previous scene without painting a partial room', () => {
  const context = new RecordingContext();
  SceneRenderer.draw(context, scene(), template, Viewport.fit(template, 40, 40, 20), '', [], false);
  assert.equal(context.calls.some((call) => call.name === 'clearRect'), true);
  assert.equal(context.calls.some((call) => call.name === 'translate'), false);
  const invalid = new RecordingContext();
  SceneRenderer.draw(invalid, scene(), template, Viewport.fit(template, Infinity, 40, 20), '', [], false);
  assert.equal(invalid.calls.some((call) => call.name === 'clearRect'), false);
});

console.log(`Canvas: ${passed} passed, ${failed} failed`);
if (failed > 0) process.exitCode = 1;

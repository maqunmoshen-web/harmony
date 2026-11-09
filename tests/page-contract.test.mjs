import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const sourceRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../entry/src/main/ets');
const read = (name) => readFileSync(path.join(sourceRoot, name), 'utf8');
let passed = 0;
let failed = 0;
function test(name, run) {
  try {
    run();
    passed++;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed++;
    console.error(`FAIL  ${name}\n${error.stack}`);
  }
}

// Execute plain lifecycle and read-model methods from the real ArkUI source.
// Rendering itself still requires an SDK build and device UI verification.
function method(source, name, scope = {}) {
  const signature = new RegExp(`(?:private )?${name}\\(\\): (?:void|string) \\{`);
  const match = signature.exec(source);
  assert.ok(match, `Missing ${name}`);
  const start = match.index + match[0].length;
  let end = start;
  let depth = 1;
  while (depth > 0 && end < source.length) {
    if (source[end] === '{') depth++;
    if (source[end] === '}') depth--;
    end++;
  }
  assert.equal(depth, 0);
  return vm.runInNewContext(`(function () {${source.slice(start, end - 1)}\n})`, scope);
}

console.log('\nPage component contracts');

test('the documented automation entry points exist independently of display labels', () => {
  const contracts = new Map([
    ['pages/HomeScreen.ets', ['new-space']],
    ['pages/EditorScreen.ets', ['action-save', 'action-undo', 'action-redo', 'selected-item-properties']],
    ['components/LayoutCanvas.ets', ['editor-canvas']],
    ['components/EditorToolbar.ets', ['action-scale-up', 'action-scale-down', 'action-rotate', 'action-delete']],
    ['components/SavePlanDialog.ets', ['plan-name-input', 'save-confirm']],
    ['components/Toast.ets', ['save-result']],
    ['components/ConflictBanner.ets', ['conflict-summary']]
  ]);
  for (const [file, ids] of contracts) {
    const source = read(file);
    for (const id of ids) {
      assert.ok(source.includes(`.id('${id}')`), `${file}: ${id}`);
    }
  }
  for (const [file, prefix, identity] of [
    ['components/TemplateCard.ets', 'template-', 'this.template.id'],
    ['components/ItemPalette.ets', 'item-type-', 'this.type.id'],
    ['components/PlanCard.ets', 'plan-card-', 'this.summary.plan.id']
  ]) {
    assert.ok(read(file).includes('.id(`' + prefix + '${' + identity + '}`)'), file);
  }
});

test('unmounted components cancel delayed entrances before they can update state', () => {
  for (const file of ['pages/HomeScreen.ets', 'pages/TemplateScreen.ets',
    'components/PlanCard.ets', 'components/TemplateCard.ets',
    'components/SavePlanDialog.ets', 'components/UnsavedDialog.ets', 'components/Toast.ets']) {
    const pending = new Map();
    let next = 0;
    let animations = 0;
    const scope = {
      setTimeout(callback) { pending.set(++next, callback); return next; },
      clearTimeout(handle) { pending.delete(handle); },
      animateTo(options, callback) { animations++; callback(); },
      AppMotion: { base: 200, slow: 400, stagger: 40 },
      Curve: { Friction: 'friction' }
    };
    const instance = { active: true, index: 2, initialName: '保留输入', entranceTimer: -1 };
    const source = read(file);
    instance.finishEntrance = method(source, 'finishEntrance', scope);
    method(source, 'aboutToAppear', scope).call(instance);
    assert.equal(pending.size, 1, file);
    method(source, 'aboutToDisappear', scope).call(instance);
    for (const callback of pending.values()) callback();
    assert.equal(pending.size, 0, file);
    assert.equal(animations, 0, file);
  }
});

test('backgrounding cancels entrances and preserves a complete state without more animation', () => {
  for (const file of ['pages/HomeScreen.ets', 'pages/TemplateScreen.ets',
    'components/PlanCard.ets', 'components/TemplateCard.ets',
    'components/SavePlanDialog.ets', 'components/UnsavedDialog.ets', 'components/Toast.ets']) {
    const pending = new Map();
    let next = 0;
    let animations = 0;
    const scope = {
      setTimeout(callback) { pending.set(++next, callback); return next; },
      clearTimeout(handle) { pending.delete(handle); },
      animateTo(options, callback) { animations++; callback(); },
      AppMotion: { base: 200, slow: 400, stagger: 40 },
      Curve: { Friction: 'friction' }
    };
    const source = read(file);
    const instance = { active: true, index: 2, initialName: '输入仍保留', entranceTimer: -1, draw() {} };
    instance.finishEntrance = method(source, 'finishEntrance', scope);
    const appear = method(source, 'aboutToAppear', scope);
    appear.call(instance);
    instance.active = false;
    method(source, 'onActiveChanged', scope).call(instance);
    for (const callback of pending.values()) callback();
    assert.equal(pending.size, 0, file);
    assert.equal(animations, 0, file);
    if (file.includes('PlanCard') || file.includes('TemplateCard')) {
      assert.equal(instance.appear, 1);
      assert.equal(instance.appearOffset, 0);
    } else assert.ok(instance.entered === 1 || instance.entered === true);
    appear.call(instance);
    assert.equal(pending.size, 0, `${file}: no background entrance`);
    if (file.includes('SavePlanDialog')) assert.equal(instance.name, '输入仍保留');
  }
});

test('preview lifecycle suppresses background draws and resumes only visible work', () => {
  const source = read('components/PreviewCanvas.ets');
  const activity = [];
  const instance = {
    active: false, mounted: true, visible: true, ready: true,
    canvasWidth: 120, canvasHeight: 100,
    scheduler: { setActive(value) { activity.push(value); } },
    scheduleDraw() {}
  };
  const update = method(source, 'onActiveChanged');
  update.call(instance);
  assert.deepEqual(activity, [false]);
  // No renderer/catalog is injected: a background draw must return before using it.
  method(source, 'draw').call(instance);
  instance.active = true;
  update.call(instance);
  instance.visible = false;
  update.call(instance);
  assert.deepEqual(activity, [false, true, false]);
});

test('selected properties expose logical position, scale and rotation as readable text', () => {
  const source = read('pages/EditorScreen.ets');
  const format = method(source, 'selectedProperties', { ItemCatalog: { label: () => '床' } });
  assert.equal(format.call({ selectedItem: () => undefined }), '');
  const text = format.call({ selectedItem: () => ({ typeId: 'bed', x: 123.45,
    y: 67.89, scale: 1.2, rotation: 270 }) });
  for (const expected of ['床', '123.5', '67.9', '120%', '270°']) assert.ok(text.includes(expected));
});

console.log(`Page contracts: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

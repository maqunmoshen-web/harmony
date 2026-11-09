import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run through tests/run-domain-tests.mjs');
const require = createRequire(import.meta.url);
const { AppController } = require(path.join(root, 'state/AppController.js'));
const { SpacePlan, PlacedItem, PlanSummary } = require(path.join(root, 'model/SpacePlan.js'));
const { OperationResult, ErrorCode } = require(path.join(root, 'model/Errors.js'));
const { PlanListResult, ReadWarning } = require(path.join(root, 'repository/PlanRepository.js'));
const { FixedClock, FixedIdSource, UniqueIdSource } = require(path.join(root, 'platform/Ids.js'));

const NOW = '2026-11-09T02:00:00.000Z';
const success = (value) => OperationResult.success(value);
const failure = (code, message) => OperationResult.failure(code, message);
const listResult = (plans = [], warnings = [], existingIds = plans.map((entry) => entry.id)) =>
  success(new PlanListResult(plans.map((plan) => new PlanSummary(plan.clone(), 0, 0)), warnings, existingIds));
const fixture = (id = 'saved-plan', name = '同名方案', template = 'dorm') =>
  new SpacePlan(1, id, name, template,
    [new PlacedItem(`${id}-chair`, 'chair', 100, 100, 50, 50, 1, 0)], NOW, NOW);
const deferred = () => {
  let resolve;
  let reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
};
const tick = () => new Promise((resolve) => setImmediate(resolve));

class FakeRepository {
  plans = new Map();
  listCalls = 0;
  loadCalls = [];
  saveCalls = [];
  onList;
  onLoad;
  onSave;

  constructor(plans = []) {
    for (const plan of plans) this.plans.set(plan.id, plan.clone());
  }

  async list() {
    this.listCalls++;
    if (this.onList) return this.onList(this.listCalls);
    return listResult([...this.plans.values()]);
  }

  async load(id) {
    this.loadCalls.push(id);
    if (this.onLoad) return this.onLoad(id);
    return this.plans.has(id) ? success(this.plans.get(id).clone()) : failure(ErrorCode.PLAN_NOT_FOUND, '方案不存在');
  }

  async save(plan) {
    this.saveCalls.push(plan.clone());
    if (this.onSave) return this.onSave(plan.clone());
    this.plans.set(plan.id, plan.clone());
    return success(plan.clone());
  }
}

function controller(repository = new FakeRepository()) {
  return new AppController(repository, new FixedClock(NOW), new UniqueIdSource(new FixedIdSource()));
}

async function newEditor(repository = new FakeRepository(), template = 'dorm') {
  const app = controller(repository);
  await app.reloadPlans();
  app.openNewSpace();
  app.chooseTemplate(template);
  app.createPlan();
  assert.equal(app.view().screen, 'editor');
  return app;
}

let passed = 0;
let failed = 0;
async function test(name, fn) {
  try {
    await fn();
    passed++;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed++;
    console.error(`FAIL  ${name}\n      ${error.stack}`);
  }
}

console.log('\nM-06 application controller tests');

await test('startup publishes LOADING and distinguishes empty, ready and directory-error states with retry', async () => {
  const repo = new FakeRepository();
  const app = controller(repo);
  const statuses = [];
  app.subscribe((view) => statuses.push(view.home.status));
  const pending = deferred();
  repo.onList = () => pending.promise;
  const loading = app.reloadPlans();
  assert.equal(app.view().home.status, 'LOADING');
  pending.resolve(listResult());
  await loading;
  assert.equal(app.view().home.status, 'EMPTY');
  repo.onList = () => failure(ErrorCode.READ_FAILED, '目录不可读');
  await app.reloadPlans();
  assert.equal(app.view().home.status, 'ERROR');
  assert.equal(app.view().home.error, '目录不可读');
  repo.onList = () => listResult([fixture()]);
  await app.reloadPlans();
  assert.equal(app.view().home.status, 'READY');
  assert.equal(app.view().home.error, '');
  assert.equal(app.view().home.plans.length, 1);
  assert.ok(statuses.includes('EMPTY') && statuses.includes('ERROR') && statuses.includes('READY'));
  app.dispose();
});

await test('single-file warnings coexist with valid cards and with an otherwise empty list', async () => {
  const repo = new FakeRepository();
  const warning = new ReadWarning('broken', ErrorCode.CORRUPT_DATA, '损坏方案已跳过');
  repo.onList = () => listResult([fixture()], [warning], ['saved-plan', 'broken']);
  const app = controller(repo);
  await app.reloadPlans();
  assert.equal(app.view().home.status, 'READY');
  assert.equal(app.view().home.plans.length, 1);
  assert.deepEqual(app.view().home.warnings.map((entry) => [entry.planId, entry.code, entry.message]),
    [['broken', ErrorCode.CORRUPT_DATA, '损坏方案已跳过']]);
  repo.onList = () => listResult([], [warning], ['broken']);
  await app.reloadPlans();
  assert.equal(app.view().home.status, 'EMPTY');
  assert.equal(app.view().home.warnings.length, 1);
  app.dispose();
});

await test('missing storage and thrown directory reads surface errors instead of an empty home', async () => {
  const app = new AppController(undefined, new FixedClock(NOW), new UniqueIdSource(new FixedIdSource()));
  await app.reloadPlans();
  assert.equal(app.view().home.status, 'ERROR');
  const repo = new FakeRepository();
  repo.onList = () => { throw new Error('platform details'); };
  const throwing = controller(repo);
  await throwing.reloadPlans();
  assert.equal(throwing.view().home.status, 'ERROR');
  assert.equal(throwing.view().home.error.includes('platform details'), false);
  app.dispose();
  throwing.dispose();
});

await test('late list batches cannot replace the latest home snapshot', async () => {
  const repo = new FakeRepository();
  const first = deferred();
  const second = deferred();
  repo.onList = (call) => call === 1 ? first.promise : second.promise;
  const app = controller(repo);
  const older = app.reloadPlans();
  const newer = app.reloadPlans();
  second.resolve(listResult([fixture('latest')]));
  await newer;
  first.resolve(failure(ErrorCode.READ_FAILED, '过期错误'));
  await older;
  assert.equal(app.view().home.status, 'READY');
  assert.equal(app.view().home.plans[0].plan.id, 'latest');
  assert.equal(app.view().home.error, '');
  app.dispose();
});

await test('both templates create sessions and all six catalog items enter the current plan', async () => {
  for (const template of ['dorm', 'booth']) {
    const app = await newEditor(new FakeRepository(), template);
    for (const type of ['bed', 'desk', 'chair', 'cabinet', 'display', 'plant']) {
      app.edit((store) => store.add(type));
    }
    const view = app.view();
    assert.equal(view.editor.plan.templateId, template);
    assert.deepEqual(view.editor.plan.items.map((item) => item.typeId),
      ['bed', 'desk', 'chair', 'cabinet', 'display', 'plant']);
    assert.equal(new Set(view.editor.plan.items.map((item) => item.id)).size, 6);
    assert.equal(view.editor.selectedItemId, view.editor.plan.items[5].id);
    assert.equal(view.editor.canUndo, true);
    app.dispose();
  }
});

await test('unknown templates stay on selection and unreadable or loading storage blocks ID allocation', async () => {
  const repo = new FakeRepository();
  const app = controller(repo);
  app.openNewSpace();
  app.chooseTemplate('dorm');
  app.createPlan();
  assert.equal(app.view().screen, 'template');
  assert.ok(app.view().pageError.length > 0);
  repo.onList = () => failure(ErrorCode.READ_FAILED, '目录不可读');
  await app.reloadPlans();
  app.createPlan();
  assert.equal(app.view().screen, 'template');
  assert.equal(app.view().sessionId, 0);
  assert.ok(app.view().pageError.length > 0);
  repo.onList = undefined;
  await app.reloadPlans();
  app.chooseTemplate('unknown');
  app.createPlan();
  assert.equal(app.view().screen, 'template');
  assert.ok(app.view().pageError.length > 0);
  app.chooseTemplate('booth');
  app.createPlan();
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().editor.plan.templateId, 'booth');
  app.dispose();
});

await test('existing file IDs are reserved even when unreadable files have no cards', async () => {
  const repo = new FakeRepository();
  repo.onList = () => listResult([], [new ReadWarning('plan-1', ErrorCode.CORRUPT_DATA, '损坏')], ['plan-1']);
  const app = await newEditor(repo);
  assert.notEqual(app.view().editor.plan.id, 'plan-1');
  app.dispose();
});

await test('same-name plans open by ID and duplicate clicks issue one load', async () => {
  const a = fixture('plan-a');
  const b = fixture('plan-b', '同名方案', 'booth');
  const repo = new FakeRepository([a, b]);
  const pending = deferred();
  repo.onLoad = () => pending.promise;
  const app = controller(repo);
  await app.reloadPlans();
  const opening = app.openPlan('plan-b');
  await app.openPlan('plan-a');
  assert.deepEqual(repo.loadCalls, ['plan-b']);
  assert.equal(app.view().opening, true);
  pending.resolve(success(b));
  await opening;
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().editor.plan.id, 'plan-b');
  assert.equal(app.view().editor.plan.templateId, 'booth');
  assert.equal(app.view().editor.isDirty, false);
  assert.equal(app.view().opening, false);
  app.dispose();
});

await test('failed and thrown opens retain the list and expose readable errors', async () => {
  const repo = new FakeRepository([fixture()]);
  const app = controller(repo);
  await app.reloadPlans();
  repo.onLoad = () => failure(ErrorCode.CORRUPT_DATA, '方案数据已损坏');
  await app.openPlan('saved-plan');
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().home.plans.length, 1);
  assert.equal(app.view().pageError, '方案数据已损坏');
  repo.onLoad = () => { throw new Error('raw filesystem stack'); };
  await app.openPlan('saved-plan');
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().opening, false);
  assert.equal(app.view().pageError.includes('raw filesystem stack'), false);
  app.dispose();
});

await test('leaving home or entering the background invalidates a pending open', async () => {
  for (const transition of ['new', 'background']) {
    const repo = new FakeRepository([fixture()]);
    const pending = deferred();
    repo.onLoad = () => pending.promise;
    const app = controller(repo);
    await app.reloadPlans();
    const opening = app.openPlan('saved-plan');
    if (transition === 'new') app.openNewSpace();
    else app.setActive(false);
    pending.resolve(success(fixture()));
    await opening;
    assert.equal(app.view().screen, transition === 'new' ? 'template' : 'home');
    assert.equal(app.view().opening, false);
    assert.equal(app.view().sessionId, 0);
    app.dispose();
  }
});

await test('invalid names retain draft input, never rename the session and never call the repository', async () => {
  const repo = new FakeRepository();
  const app = await newEditor(repo);
  app.edit((store) => store.add('chair'));
  app.openSave();
  assert.equal(app.view().saveDialog.draftName, '');
  for (const name of ['   ', '😀'.repeat(31)]) {
    app.changeSaveName(name);
    await app.saveCurrent(name);
    assert.equal(app.view().saveDialog.isVisible, true);
    assert.equal(app.view().saveDialog.draftName, name);
    assert.ok(app.view().saveDialog.validationMessage.length > 0);
    assert.equal(app.view().editor.plan.name, '');
    assert.equal(app.view().editor.isSaving, false);
  }
  assert.equal(repo.saveCalls.length, 0);
  app.dispose();
});

await test('pending save locks duplicate confirm, editing, dialog cancellation and every leave route', async () => {
  const repo = new FakeRepository();
  const pending = deferred();
  repo.onSave = () => pending.promise;
  const app = await newEditor(repo);
  app.edit((store) => store.add('bed'));
  app.openSave();
  const saving = app.saveCurrent('  阅读角😀  ');
  assert.equal(app.view().editor.isSaving, true);
  const before = JSON.stringify(app.view().editor.plan);
  await app.saveCurrent('重复');
  app.changeSaveName('锁定期间');
  app.cancelSave();
  assert.equal(app.requestLeave(), true);
  app.openNewSpace();
  app.edit((store) => store.add('desk'));
  assert.equal(repo.saveCalls.length, 1);
  assert.equal(JSON.stringify(app.view().editor.plan), before);
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().saveDialog.isVisible, true);
  assert.equal(app.view().saveDialog.draftName, '  阅读角😀  ');
  pending.resolve(success(repo.saveCalls[0].clone()));
  await saving;
  assert.equal(app.view().editor.isSaving, false);
  assert.equal(app.view().editor.isDirty, false);
  assert.equal(app.view().editor.plan.name, '阅读角😀');
  assert.equal(app.view().saveDialog.isVisible, false);
  app.dispose();
});

await test('failed save retains layout, ID, history, dirty state and draft for a same-ID retry', async () => {
  const repo = new FakeRepository();
  const app = await newEditor(repo);
  app.edit((store) => store.add('bed'));
  app.edit((store) => store.add('chair'));
  const original = app.view().editor.plan.clone();
  app.openSave();
  repo.onSave = () => failure(ErrorCode.WRITE_FAILED, '磁盘空间不足');
  await app.saveCurrent('  我的宿舍  ');
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().editor.isSaving, false);
  assert.equal(app.view().editor.isDirty, true);
  assert.deepEqual(app.view().editor.plan, original);
  assert.equal(app.view().editor.canUndo, true);
  assert.equal(app.view().saveDialog.draftName, '  我的宿舍  ');
  assert.equal(app.view().saveDialog.validationMessage, '磁盘空间不足');
  assert.equal(app.view().saveDialog.isVisible, true);
  repo.onSave = undefined;
  await app.saveCurrent(app.view().saveDialog.draftName);
  assert.equal(repo.saveCalls.length, 2);
  assert.equal(repo.saveCalls[0].id, repo.saveCalls[1].id);
  assert.equal(app.view().editor.plan.id, original.id);
  assert.equal(app.view().editor.isDirty, false);
  assert.equal(app.view().editor.conflicts.length, 1);
  assert.equal(app.view().home.plans.length, 1);
  app.dispose();
});

await test('thrown saves unlock editing and preserve a previously saved name', async () => {
  const repo = new FakeRepository([fixture()]);
  const app = controller(repo);
  await app.reloadPlans();
  await app.openPlan('saved-plan');
  app.edit((store) => store.add('plant'));
  app.openSave();
  assert.equal(app.view().saveDialog.draftName, '同名方案');
  repo.onSave = () => { throw new Error('platform stack'); };
  await app.saveCurrent('新名称');
  assert.equal(app.view().editor.plan.name, '同名方案');
  assert.equal(app.view().saveDialog.draftName, '新名称');
  assert.equal(app.view().editor.isSaving, false);
  assert.equal(app.view().editor.isDirty, true);
  app.cancelSave();
  app.edit((store) => store.add('desk'));
  assert.equal(app.view().editor.plan.items.length, 3);
  app.dispose();
});

await test('continue and discard leave choices keep or release the editing session', async () => {
  const app = await newEditor();
  app.edit((store) => store.add('desk'));
  const session = app.view().sessionId;
  app.requestLeave();
  assert.equal(app.view().unsavedVisible, true);
  app.edit((store) => store.add('chair'));
  assert.equal(app.view().editor.plan.items.length, 1);
  app.resolveLeave('continue');
  assert.equal(app.view().unsavedVisible, false);
  assert.equal(app.view().sessionId, session);
  assert.equal(app.view().editor.plan.items.length, 1);
  app.requestLeave();
  app.resolveLeave('discard');
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().sessionId, 0);
  assert.equal(app.view().editor.plan.items.length, 0);
  await tick();
  app.dispose();
});

await test('save-and-leave keeps the editor on cancel or failure, then exits only after successful commit', async () => {
  const repo = new FakeRepository();
  const app = await newEditor(repo);
  app.edit((store) => store.add('plant'));
  const session = app.view().sessionId;
  app.requestLeave();
  app.resolveLeave('save');
  assert.equal(app.view().saveDialog.isVisible, true);
  app.cancelSave();
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().sessionId, session);
  assert.equal(app.view().unsavedVisible, true);
  app.resolveLeave('save');
  repo.onSave = () => failure(ErrorCode.WRITE_FAILED, '暂时无法写入');
  await app.saveCurrent('保留草稿');
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().saveDialog.isVisible, true);
  assert.equal(app.view().editor.isDirty, true);
  repo.onSave = undefined;
  await app.saveCurrent('保留草稿');
  await tick();
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().sessionId, 0);
  assert.equal(app.view().home.status, 'READY');
  assert.equal(app.view().home.plans[0].plan.name, '保留草稿');
  app.dispose();
});

await test('a late post-exit list refresh cannot discard a new editing session', async () => {
  const repo = new FakeRepository();
  const app = await newEditor(repo);
  app.edit((store) => store.add('bed'));
  app.requestLeave();
  app.resolveLeave('save');
  const delayedRefresh = deferred();
  repo.onList = () => delayedRefresh.promise;
  await app.saveCurrent('已提交方案');
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().home.status, 'LOADING');
  app.openNewSpace();
  app.chooseTemplate('booth');
  repo.onList = () => listResult([...repo.plans.values()]);
  await app.reloadPlans();
  app.createPlan();
  app.edit((store) => store.add('display'));
  const current = app.view();
  delayedRefresh.resolve(listResult());
  await tick();
  assert.equal(app.view().screen, 'editor');
  assert.equal(app.view().sessionId, current.sessionId);
  assert.deepEqual(app.view().editor.plan, current.editor.plan);
  assert.equal(app.view().home.status, 'READY');
  app.dispose();
});

await test('clean sessions leave directly and template return shares the page back handler', async () => {
  const repo = new FakeRepository([fixture()]);
  const app = controller(repo);
  await app.reloadPlans();
  assert.equal(app.requestLeave(), false);
  app.openNewSpace();
  assert.equal(app.requestLeave(), true);
  assert.equal(app.view().screen, 'home');
  await app.openPlan('saved-plan');
  assert.equal(app.view().editor.isDirty, false);
  app.requestLeave();
  assert.equal(app.view().screen, 'home');
  assert.equal(app.view().unsavedVisible, false);
  await tick();
  app.dispose();
});

await test('backgrounding cancels a drag to its initial layout and blocks editing until foregrounded', async () => {
  const app = await newEditor();
  app.edit((store) => store.add('chair'));
  const before = app.view().editor.plan.clone();
  const id = before.items[0].id;
  app.edit((store) => store.beginDrag(id));
  app.edit((store) => store.updateDrag(-250, -150));
  assert.equal(app.view().editor.isDragging, true);
  assert.notEqual(app.view().editor.plan.items[0].x, before.items[0].x);
  app.setActive(false);
  assert.equal(app.view().active, false);
  assert.equal(app.view().editor.isDragging, false);
  assert.deepEqual(app.view().editor.plan, before);
  app.edit((store) => store.add('bed'));
  assert.equal(app.view().editor.plan.items.length, 1);
  app.setActive(true);
  app.edit((store) => store.add('bed'));
  assert.equal(app.view().editor.plan.items.length, 2);
  app.dispose();
});

await test('disposing during save, list or open ignores late completions and emits no more snapshots', async () => {
  for (const operation of ['save', 'list', 'open']) {
    const repo = new FakeRepository([fixture()]);
    const app = operation === 'save' ? await newEditor(repo) : controller(repo);
    if (operation !== 'save') await app.reloadPlans();
    const pending = deferred();
    let action;
    if (operation === 'save') {
      app.edit((store) => store.add('chair'));
      app.openSave();
      repo.onSave = () => pending.promise;
    } else if (operation === 'list') repo.onList = () => pending.promise;
    else repo.onLoad = () => pending.promise;
    let notifications = 0;
    app.subscribe(() => notifications++);
    if (operation === 'save') action = app.saveCurrent('迟到保存');
    else if (operation === 'list') action = app.reloadPlans();
    else action = app.openPlan('saved-plan');
    app.dispose();
    const count = notifications;
    pending.resolve(operation === 'list' ? listResult([fixture('late')])
      : success(operation === 'save' ? repo.saveCalls[0].clone() : fixture()));
    await action;
    app.openNewSpace();
    app.setActive(false);
    app.subscribe(() => notifications++);
    assert.equal(notifications, count);
  }
});

await test('home, editor, warnings, conflicts and dialog snapshots are isolated across readers', async () => {
  const repo = new FakeRepository([fixture()]);
  const warning = new ReadWarning('bad', ErrorCode.CORRUPT_DATA, '原提示');
  repo.onList = () => listResult([...repo.plans.values()], [warning]);
  const app = controller(repo);
  await app.reloadPlans();
  const home = app.view();
  home.home.plans[0].plan.name = '外部改名';
  home.home.plans[0].plan.items[0].x = 0;
  home.home.warnings[0].message = '外部改提示';
  home.saveDialog.draftName = '外部输入';
  assert.equal(app.view().home.plans[0].plan.name, '同名方案');
  assert.equal(app.view().home.plans[0].plan.items[0].x, 100);
  assert.equal(app.view().home.warnings[0].message, '原提示');
  assert.equal(app.view().saveDialog.draftName, '');
  app.openNewSpace();
  app.chooseTemplate('dorm');
  app.createPlan();
  app.edit((store) => store.add('chair'));
  app.edit((store) => store.add('chair'));
  let observed;
  const unsubscribeMutator = app.subscribe((view) => {
    view.editor.plan.items[0].x = -999;
    view.editor.conflicts[0].itemIds.push('fake');
  });
  const unsubscribeObserver = app.subscribe((view) => { observed = view; });
  assert.equal(observed.editor.plan.items[0].x, 300);
  assert.equal(observed.editor.conflicts[0].itemIds.includes('fake'), false);
  const copy = app.view();
  copy.editor.conflicts[0].kind = 'changed';
  copy.editor.plan.items[0].rotation = 90;
  assert.equal(app.view().editor.conflicts[0].kind, 'OVERLAP');
  assert.equal(app.view().editor.plan.items[0].rotation, 0);
  unsubscribeMutator();
  unsubscribeObserver();
  app.dispose();
});

await test('a stale toast timeout cannot erase a newer result and unsubscribe stops notifications', async () => {
  const app = await newEditor();
  let notifications = 0;
  const unsubscribe = app.subscribe(() => notifications++);
  app.edit((store) => store.add('unknown-first'));
  const oldRevision = app.view().toastRevision;
  app.edit((store) => store.add('unknown-second'));
  const current = app.view();
  assert.ok(current.toastRevision > oldRevision);
  assert.equal(current.toastKind, 'error');
  assert.ok(current.toastMessage.length > 0);
  app.clearToast(oldRevision);
  assert.equal(app.view().toastMessage, current.toastMessage);
  unsubscribe();
  const count = notifications;
  app.clearToast(current.toastRevision);
  assert.equal(app.view().toastMessage, '');
  assert.equal(notifications, count);
  app.dispose();
});

console.log(`\nM-06: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

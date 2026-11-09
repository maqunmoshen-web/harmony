import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
import { existsSync, readFileSync } from 'node:fs';
import vm from 'node:vm';

const root = process.env.DOMAIN_TMP;
if (!root) throw new Error('Run tests via tests/run-domain-tests.mjs');
const load = async (relative) => {
  const module = await import(pathToFileURL(path.join(root, relative)).href);
  return module.default ?? module;
};
const { SpacePlan, PlacedItem } = await load('model/SpacePlan.js');
const { FixedClock } = await load('platform/Ids.js');
const { PlanCodec } = await load('repository/PlanCodec.js');
const { PlanRepository } = await load('repository/PlanRepository.js');
const { FileStoreError } = await load('repository/PlanStore.js');
let passed = 0;
let failed = 0;
async function test(name, fn) {
  try {
    await fn();
    passed += 1;
    console.log(`  ok  ${name}`);
  } catch (error) {
    failed += 1;
    console.error(`FAIL  ${name}\n      ${error.stack}`);
  }
}
const time = '2026-11-09T02:00:00.000Z';
const clock = () => new FixedClock('2026-11-09T03:00:00.000Z');
function plan(id = 'plan-one', name = '同名😀方案', x = 300) {
  return new SpacePlan(1, id, name, 'dorm', [
    new PlacedItem('item-one', 'bed', x, 200, 120, 200, 1, 90)
  ], time, time);
}
const encode = (value) => {
  const result = PlanCodec.encode(value);
  assert.equal(result.ok, true);
  return result.value;
};

class FakeFileStore {
  constructor(files = new Map()) {
    this.files = new Map(files);
    this.snapshots = [];
    this.events = [];
    this.failRead = new Set();
    this.failRename = new Set();
    this.failRemove = new Set();
    this.failList = false;
    this.writeFault = '';
    this.renameCount = 0;
  }
  record(event) {
    this.events.push(event);
    this.snapshots.push({ event, files: new Map(this.files) });
  }
  async listNames() {
    if (this.failList) throw new FileStoreError('list');
    return [...this.files.keys()];
  }
  async readUtf8(name) {
    if (!this.files.has(name) || this.failRead.has(name)) throw new FileStoreError('read');
    return this.files.get(name);
  }
  async writeNewUtf8AndFlush(name, text) {
    if (this.files.has(name)) throw new FileStoreError('already-exists');
    this.files.set(name, text.slice(0, 11));
    this.record('partial-write');
    if (this.writeFault === 'short') throw new FileStoreError('short-write');
    this.files.set(name, text);
    this.record('complete-write');
    if (this.writeFault === 'flush') throw new FileStoreError('flush');
    this.record('flush-close');
    if (this.writeFault === 'corrupt') this.files.set(name, '{');
    if (this.writeFault === 'different-valid') {
      const value = PlanCodec.decode(text).value;
      value.items[0].x = 1;
      this.files.set(name, encode(value));
    }
  }
  async renameToAbsent(source, target) {
    this.renameCount += 1;
    if (this.failRename.has(this.renameCount) || !this.files.has(source) || this.files.has(target)) {
      throw new FileStoreError('rename');
    }
    this.files.set(target, this.files.get(source));
    this.files.delete(source);
    this.record(`rename:${source}->${target}`);
  }
  async removeIfExists(name) {
    if (this.failRemove.has(name) || (this.failRemove.has('*.tmp') && name.endsWith('.tmp'))) {
      throw new FileStoreError('remove');
    }
    this.files.delete(name);
    this.record(`remove:${name}`);
  }
}

console.log('\nM-05 persistence and recovery tests');

await test('three duplicate-name plans survive repository reconstruction and update by ID', async () => {
  const store = new FakeFileStore();
  const repository = new PlanRepository(store, clock());
  for (const id of ['plan-c', 'plan-a', 'plan-b']) {
    assert.equal((await repository.save(plan(id))).ok, true);
  }
  const restarted = new PlanRepository(store, clock());
  const listed = await restarted.list();
  assert.deepEqual(listed.value.plans.map(entry => entry.plan.id), ['plan-a', 'plan-b', 'plan-c']);
  assert.equal(listed.value.plans.every(entry => entry.plan.name === '同名😀方案'), true);
  assert.equal(listed.value.warnings.length, 0);
  const updated = plan('plan-b', '新名', 100);
  updated.createdAt = '2026-11-09T02:30:00.000Z';
  updated.updatedAt = updated.createdAt;
  assert.equal((await restarted.save(updated)).value.createdAt, time);
  assert.equal((await restarted.list()).value.plans.length, 3);
  const loaded = await restarted.load('plan-b');
  assert.equal(loaded.value.items[0].x, 100);
  loaded.value.items[0].x = 500;
  assert.equal((await restarted.load('plan-b')).value.items[0].x, 100);
});

await test('missing main recovers backup, ignores uncommitted tmp and emits per-plan warning', async () => {
  const store = new FakeFileStore(new Map([
    ['plan-one.bak', encode(plan())], ['plan-one.interrupted.tmp', encode(plan('plan-one', '未提交', 10))]
  ]));
  const listed = await new PlanRepository(store, clock()).list();
  assert.equal(listed.value.plans.length, 1);
  assert.equal(listed.value.plans[0].plan.items[0].x, 300);
  assert.equal(listed.value.warnings[0].planId, 'plan-one');
  assert.equal(listed.value.warnings[0].code, 'RECOVERED_BACKUP');
  assert.equal(store.files.has('plan-one.json'), true);
  assert.equal(store.files.has('plan-one.bak'), false);
  assert.equal(store.files.has('plan-one.interrupted.tmp'), true);
});

await test('corrupt main is preserved separately before a valid backup is recovered', async () => {
  const corrupt = '{truncated main';
  const store = new FakeFileStore(new Map([
    ['plan-one.json', corrupt], ['plan-one.bak', encode(plan())]
  ]));
  const listed = await new PlanRepository(store, clock()).list();
  assert.equal(listed.value.plans.length, 1);
  const quarantined = [...store.files.keys()].filter(name => name.endsWith('.corrupt'));
  assert.equal(quarantined.length, 1);
  assert.equal(store.files.get(quarantined[0]), corrupt);
  assert.equal(listed.value.warnings[0].code, 'RECOVERED_BACKUP');
});

await test('valid main wins over backup; cleanup failure stays a warning', async () => {
  const store = new FakeFileStore(new Map([
    ['plan-one.json', encode(plan('plan-one', '已提交', 10))], ['plan-one.bak', encode(plan())]
  ]));
  store.failRemove.add('plan-one.bak');
  const listed = await new PlanRepository(store, clock()).list();
  assert.equal(listed.ok, true);
  assert.equal(listed.value.plans[0].plan.items[0].x, 10);
  assert.equal(listed.value.warnings[0].code, 'BACKUP_CLEANUP_FAILED');
  assert.equal(store.files.has('plan-one.bak'), true);
});

await test('future main never silently downgrades to backup and cannot be overwritten', async () => {
  const future = JSON.parse(encode(plan()));
  future.schemaVersion = 7;
  const text = JSON.stringify(future);
  const store = new FakeFileStore(new Map([
    ['plan-one.json', text], ['plan-one.bak', encode(plan())]
  ]));
  const repository = new PlanRepository(store, clock());
  assert.equal((await repository.load('plan-one')).error.code, 'UNSUPPORTED_VERSION');
  assert.equal((await repository.save(plan())).error.code, 'UNSUPPORTED_VERSION');
  assert.equal(store.files.get('plan-one.json'), text);
  assert.equal(store.files.has('plan-one.bak'), true);
  assert.equal((await repository.list()).value.warnings[0].code, 'UNSUPPORTED_VERSION');
});

await test('unreadable main and directory failures cannot masquerade as missing plans', async () => {
  const store = new FakeFileStore(new Map([
    ['plan-one.json', encode(plan())], ['plan-one.bak', encode(plan())]
  ]));
  store.failRead.add('plan-one.json');
  const repository = new PlanRepository(store, clock());
  assert.equal((await repository.load('plan-one')).error.code, 'READ_FAILED');
  assert.equal((await repository.save(plan())).error.code, 'READ_FAILED');
  assert.equal(store.events.length, 0);
  store.failList = true;
  assert.equal((await repository.list()).error.code, 'READ_FAILED');
  assert.equal((await repository.save(plan())).error.code, 'READ_FAILED');
  store.failList = false;
  store.failRead.clear();
  assert.equal((await repository.load('plan-one')).ok, true);
});

await test('invalid files are isolated; temporary and corrupt artifacts reserve IDs without producing cards', async () => {
  const store = new FakeFileStore(new Map([
    ['valid.json', encode(plan('valid'))], ['broken.json', '{'], ['broken.bak', '{'],
    ['pending.tx.tmp', '{'], ['retained.tx.corrupt', '{'], ['unrelated.txt', 'keep'],
    ['../escape.json', '{'], ['wrong-id.json', encode(plan('valid'))]
  ]));
  const before = new Map(store.files);
  const listed = await new PlanRepository(store, clock()).list();
  assert.equal(listed.value.plans.length, 1);
  assert.equal(listed.value.warnings.length, 2);
  assert.deepEqual(listed.value.existingIds, ['broken', 'pending', 'retained', 'valid', 'wrong-id']);
  assert.deepEqual(store.files, before);
});

await test('recovery rename failures report WRITE_FAILED and preserve recoverable data', async () => {
  for (const failAt of [1, 2]) {
    const store = new FakeFileStore(new Map([
      ['plan-one.json', '{original'], ['plan-one.bak', encode(plan())]
    ]));
    store.failRename.add(failAt);
    const repository = new PlanRepository(store, clock());
    assert.equal((await repository.load('plan-one')).error.code, 'WRITE_FAILED');
    assert.equal([...store.files.values()].includes('{original'), true);
    assert.equal(store.files.has('plan-one.bak'), true);
    store.failRename.clear();
    assert.equal((await new PlanRepository(store, clock()).load('plan-one')).ok, true);
  }
});

await test('short write, flush failure and failed readback leave previous commit untouched', async () => {
  for (const fault of ['short', 'flush', 'corrupt', 'different-valid']) {
    const original = encode(plan());
    const store = new FakeFileStore(new Map([['plan-one.json', original]]));
    store.writeFault = fault;
    const repository = new PlanRepository(store, clock());
    assert.equal((await repository.save(plan('plan-one', '更新', 50))).error.code, 'WRITE_FAILED', fault);
    assert.equal(store.files.get('plan-one.json'), original);
    assert.equal([...store.files.keys()].some(name => name.endsWith('.tmp')), false);
    store.writeFault = '';
    assert.equal((await repository.save(plan('plan-one', '更新', 50))).ok, true);
  }
});

await test('failure at either replacement rename restores old main; failed rollback retains bak for later recovery', async () => {
  for (const failures of [[1], [2], [2, 3]]) {
    const original = encode(plan());
    const store = new FakeFileStore(new Map([['plan-one.json', original]]));
    store.failRename = new Set(failures);
    const repository = new PlanRepository(store, clock());
    assert.equal((await repository.save(plan('plan-one', '新布局', 50))).error.code, 'WRITE_FAILED');
    assert.equal(store.files.get('plan-one.json') ?? store.files.get('plan-one.bak'), original);
    store.failRename.clear();
    const loaded = await new PlanRepository(store, clock()).load('plan-one');
    assert.equal(loaded.value.items[0].x, 300);
    assert.equal(store.files.has('plan-one.bak'), false);
  }
});

await test('backup cleanup blocks replacement before commit, but never reverses a committed save', async () => {
  const original = encode(plan());
  const store = new FakeFileStore(new Map([
    ['plan-one.json', original], ['plan-one.bak', original]
  ]));
  store.failRemove.add('plan-one.bak');
  const repository = new PlanRepository(store, clock());
  assert.equal((await repository.save(plan('plan-one', '不能替换', 10))).error.code, 'WRITE_FAILED');
  assert.equal(store.files.get('plan-one.json'), original);
  store.failRemove.clear();
  const originalRename = store.renameToAbsent.bind(store);
  store.renameToAbsent = async (source, target) => {
    await originalRename(source, target);
    if (source.endsWith('.tmp')) store.failRemove.add('plan-one.bak');
  };
  const saved = await repository.save(plan('plan-one', '提交成功', 10));
  assert.equal(saved.ok, true);
  assert.equal(PlanCodec.decode(store.files.get('plan-one.json')).value.items[0].x, 10);
  assert.equal(store.files.has('plan-one.bak'), true);
  assert.equal((await new PlanRepository(store, clock()).load('plan-one')).value.items[0].x, 10);
});

await test('temporary cleanup failure is recorded without modifying unrelated files', async () => {
  const store = new FakeFileStore(new Map([['unrelated.txt', 'keep']]));
  store.writeFault = 'flush';
  store.failRemove.add('*.tmp');
  const repository = new PlanRepository(store, clock());
  assert.equal((await repository.save(plan())).error.code, 'WRITE_FAILED');
  const listed = await repository.list();
  assert.equal(listed.value.plans.length, 0);
  assert.equal(listed.value.warnings[0].code, 'TEMP_CLEANUP_FAILED');
  assert.equal(store.files.get('unrelated.txt'), 'keep');
});

await test('restart from every transaction stage returns one complete old or new layout', async () => {
  for (const update of [false, true]) {
    const original = plan();
    const next = plan('plan-one', '新布局', 50);
    next.items.push(new PlacedItem('item-two', 'plant', 500, 200, 50, 50, 1.7, 270));
    const store = new FakeFileStore(update ? new Map([['plan-one.json', encode(original)]]) : new Map());
    assert.equal((await new PlanRepository(store, clock()).save(next)).ok, true);
    for (const snapshot of store.snapshots) {
      const restarted = new PlanRepository(new FakeFileStore(snapshot.files), clock());
      const mainText = snapshot.files.get('plan-one.json');
      const isNew = mainText !== undefined && PlanCodec.decode(mainText).value?.name === next.name;
      const loaded = await restarted.load('plan-one');
      if (!update && !isNew) {
        assert.equal(loaded.error.code, 'PLAN_NOT_FOUND', snapshot.event);
        assert.equal((await restarted.list()).value.plans.length, 0);
      } else {
        assert.equal(loaded.ok, true, snapshot.event);
        assert.deepEqual(loaded.value.items, isNew ? next.items : original.items, snapshot.event);
      }
    }
  }
});

await test('save/load/list run serially, queued candidates are copied, and one failure does not poison retries', async () => {
  const store = new FakeFileStore();
  let release;
  let entered;
  const started = new Promise(resolve => { entered = resolve; });
  const held = new Promise(resolve => { release = resolve; });
  const write = store.writeNewUtf8AndFlush.bind(store);
  let first = true;
  store.writeNewUtf8AndFlush = async (name, text) => {
    if (first) {
      first = false;
      entered();
      await held;
      throw new FileStoreError('injected');
    }
    await write(name, text);
  };
  const repository = new PlanRepository(store, clock());
  const failing = repository.save(plan('plan-one', '会失败'));
  await started;
  const candidate = plan('plan-one', '已捕获', 10);
  const saving = repository.save(candidate);
  const loading = repository.load('plan-one');
  const listing = repository.list();
  candidate.name = '后续改写';
  candidate.items[0].x = 500;
  release();
  assert.equal((await failing).error.code, 'WRITE_FAILED');
  assert.equal((await saving).value.name, '已捕获');
  assert.equal((await loading).value.items[0].x, 10);
  assert.equal((await listing).value.plans[0].plan.name, '已捕获');
});

await test('invalid IDs, names, malformed input and invalid clock never write any file', async () => {
  const store = new FakeFileStore();
  const repository = new PlanRepository(store, clock());
  for (const value of [null, {}, plan('../escape'), plan('safe', ' ')]) {
    assert.equal((await repository.save(value)).ok, false);
  }
  assert.equal((await repository.load('../escape')).error.code, 'PLAN_NOT_FOUND');
  for (const invalidClock of [{ now: () => 'invalid' }, { now: () => { throw new Error('clock'); } }]) {
    assert.equal((await new PlanRepository(store, invalidClock).save(plan())).error.code, 'WRITE_FAILED');
  }
  assert.equal(store.files.size, 0);
});

// Execute the actual platform adapter against a recording SDK boundary. This
// verifies its UTF-8 byte/short-write/flush/close logic, not device durability.
const require = createRequire(import.meta.url);
const deveco = process.env.DEVECO_PATH || 'C:\\Program Files\\Huawei\\DevEco Studio';
const compilerPath = [process.env.DEVECO_TYPESCRIPT,
  path.join(deveco, 'tools/hvigor/hvigor/node_modules/typescript'),
  path.join(deveco, 'tools/hvigor/hvigor-ohos-plugin/node_modules/typescript')
].filter(Boolean).find(candidate => existsSync(path.join(candidate, 'lib/typescript.js')));
const ts = require(path.join(compilerPath, 'lib/typescript.js'));
const here = path.dirname(fileURLToPath(import.meta.url));
const adapterSource = readFileSync(path.join(here, '../entry/src/main/ets/platform/FileStore.ets'), 'utf8');
const adapterJs = ts.transpileModule(adapterSource, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
}).outputText;
function platformHarness() {
  const files = new Map();
  const handles = new Map();
  const events = [];
  let nextFd = 1;
  const io = {
    failWrite: false, failFlush: false, maxWrite: 3,
    OpenMode: { CREATE: 64, WRITE_ONLY: 1 },
    accessSync: name => name === '/private/plans' || files.has(name),
    mkdirSync: () => {},
    listFileSync: () => [...files.keys()].map(name => path.posix.basename(name)),
    readTextSync: name => {
      if (!files.has(name)) throw new Error('missing');
      return files.get(name).toString('utf8');
    },
    openSync: (name, mode) => {
      assert.equal(mode, 65);
      const fd = nextFd++;
      files.set(name, Buffer.alloc(0));
      handles.set(fd, { name, position: 0 });
      events.push('open');
      return { fd };
    },
    writeSync: (fd, data, options) => {
      events.push('write');
      if (io.failWrite) throw new Error('disk full');
      const incoming = Buffer.from(data);
      const count = Math.min(incoming.length, io.maxWrite);
      assert.equal(options.offset, undefined, 'continue at the descriptor cursor');
      const handle = handles.get(fd);
      const name = handle.name;
      const previous = files.get(name);
      const next = Buffer.alloc(Math.max(previous.length, handle.position + count));
      previous.copy(next);
      incoming.copy(next, handle.position, 0, count);
      files.set(name, next);
      handle.position += count;
      return count;
    },
    fsyncSync: () => {
      events.push('flush');
      if (io.failFlush) throw new Error('flush');
    },
    closeSync: file => { handles.delete(file.fd); events.push('close'); },
    renameSync: (from, to) => {
      if (!files.has(from)) throw new Error('missing');
      files.set(to, files.get(from));
      files.delete(from);
    },
    unlinkSync: name => { files.delete(name); }
  };
  const module = { exports: {} };
  const context = vm.createContext({
    module, exports: module.exports,
    require: name => {
      if (name === '@kit.CoreFileKit') return { fileIo: io };
      if (name === '@kit.ArkTS') return { util: { TextEncoder: class {
        encodeInto(text) { return Uint8Array.from(Buffer.from(text, 'utf8')); }
      } } };
      if (name === '../repository/PlanStore') return { FileStoreError };
      throw new Error(`Unexpected import ${name}`);
    }
  });
  new vm.Script(adapterJs, { filename: 'FileStore.js' }).runInContext(context);
  return { adapter: new module.exports.FilePlanStore('/private'), io, files, handles, events };
}

await test('actual FileStore adapter writes all UTF-8 bytes across short writes, flushes, then closes', async () => {
  const harness = platformHarness();
  const text = '中文😀 mixed текст';
  await harness.adapter.writeNewUtf8AndFlush('plan-one.tx.tmp', text);
  assert.equal(harness.files.get('/private/plans/plan-one.tx.tmp').toString('utf8'), text);
  assert.equal(harness.events.filter(event => event === 'write').length > 1, true);
  assert.deepEqual(harness.events.slice(-2), ['flush', 'close']);
  assert.equal(harness.handles.size, 0);
  assert.equal(await harness.adapter.readUtf8('plan-one.tx.tmp'), text);
  await assert.rejects(harness.adapter.writeNewUtf8AndFlush('plan-one.tx.tmp', 'overwrite'), FileStoreError);
  assert.equal(await harness.adapter.readUtf8('plan-one.tx.tmp'), text);
});

await test('actual FileStore closes descriptors on write/flush/zero-progress failure', async () => {
  for (const fault of ['failWrite', 'failFlush', 'zero']) {
    const harness = platformHarness();
    if (fault === 'zero') harness.io.maxWrite = 0;
    else harness.io[fault] = true;
    await assert.rejects(harness.adapter.writeNewUtf8AndFlush('plan-one.tx.tmp', '中文😀'), FileStoreError);
    assert.equal(harness.handles.size, 0, fault);
    assert.equal(harness.events.at(-1), 'close');
  }
});

await test('actual FileStore rejects overwrite rename and unsafe paths, and lists backups for recovery', async () => {
  const harness = platformHarness();
  harness.files.set('/private/plans/plan-one.json', Buffer.from('new'));
  harness.files.set('/private/plans/plan-one.bak', Buffer.from('old'));
  await assert.rejects(harness.adapter.renameToAbsent('plan-one.bak', 'plan-one.json'), FileStoreError);
  assert.equal(await harness.adapter.readUtf8('plan-one.json'), 'new');
  for (const name of ['../escape.json', '/outside.json', 'other.txt', '.hidden.json']) {
    await assert.rejects(harness.adapter.removeIfExists(name), FileStoreError);
    await assert.rejects(harness.adapter.readUtf8(name), FileStoreError);
  }
  assert.deepEqual([...(await harness.adapter.listNames())].sort(), ['plan-one.bak', 'plan-one.json']);
});

console.log(`\nM-05: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

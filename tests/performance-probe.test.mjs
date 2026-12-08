import assert from 'node:assert/strict';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { PerformanceProbe } = require(path.join(process.env.DOMAIN_TMP, 'platform/PerformanceProbe.js'));
const previousStorage = globalThis.AppStorage;
const realNow = Date.now;
let clock = 100;
let writes = 0;
const values = new Map();
globalThis.AppStorage = {
  get: (key) => values.get(key),
  setOrCreate: (key, value) => { writes++; values.set(key, value); return true; },
};
Date.now = () => clock;
let passed = 0;
let failed = 0;
function test(name, run) {
  try { run(); passed++; console.log(`  ok  ${name}`); }
  catch (error) { failed++; console.error(`FAIL  ${name}\n${error.stack}`); }
}
try {
  console.log('\nM-07 opt-in performance probe tests');
  test('ordinary app execution never records metrics or reads the clock', () => {
    assert.equal(PerformanceProbe.enabled(), false);
    assert.equal(PerformanceProbe.start(), -1);
    PerformanceProbe.record('layout', 30, 5, -1, -1);
    assert.equal(writes, 0);
    assert.equal(values.has('m07Metrics'), false);
  });
  test('enabled diagnostics distinguish Canvas submission from callback-to-submission timing', () => {
    values.set('m07MetricsEnabled', true);
    values.set('m07MetricsSession', 'first');
    const start = PerformanceProbe.start();
    clock = 112;
    PerformanceProbe.record('layout', 30, 5, start, 90);
    assert.deepEqual(JSON.parse(values.get('m07Metrics')), [{
      planId: 'layout', itemCount: 30, revision: 5, drawMs: 12, inputToDrawMs: 22, recordedAt: 112,
    }]);
    PerformanceProbe.record('layout', 30, 6, 110, -1);
    assert.equal(JSON.parse(values.get('m07Metrics'))[1].inputToDrawMs, -1);
  });
  test('new test sessions discard earlier samples and retain only a bounded recent history', () => {
    values.set('m07MetricsSession', 'second');
    for (let index = 0; index < 300; index++) PerformanceProbe.record('new', 30, index, 110, -1);
    const samples = JSON.parse(values.get('m07Metrics'));
    assert.equal(samples.length, 256);
    assert.equal(samples[0].revision, 44);
    assert.equal(samples[255].revision, 299);
    assert.ok(samples.every((sample) => sample.planId === 'new'));
  });
  test('turning sampling off preserves recorded evidence without further writes', () => {
    values.set('m07MetricsEnabled', false);
    const before = values.get('m07Metrics');
    const count = writes;
    PerformanceProbe.record('other', 1, 1, 110, 100);
    assert.equal(writes, count);
    assert.equal(values.get('m07Metrics'), before);
  });
} finally {
  Date.now = realNow;
  if (previousStorage === undefined) delete globalThis.AppStorage;
  else globalThis.AppStorage = previousStorage;
}
console.log(`Performance probe: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

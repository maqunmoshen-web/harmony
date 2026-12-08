import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { commandSucceeded, parseSuiteCounts, projectMetadata, reportMarkdown, runCommand,
  assertSafeToken, buildCaseResults, instrumentationResults, validateDeviceEvidence, TEST_CASES } from '../tools/test-support.mjs';
import { parseVerifyArgs, verify } from '../tools/verify.mjs';
import { expectedLayouts, fixtureFromLogs, parseRestartArgs, phaseSucceeded, runRestart, stageCommands } from '../tools/restart-recovery.mjs';
import { buildProjectArgs } from '../tools/deveco-mcp.mjs';
import { discoverDeviceTests, evaluateDeviceRun, ordinaryCaseEvidence, parseDeviceArgs, runDeviceTests } from '../tools/device-tests.mjs';
import { mergeDeviceEvidence, parseMergeArgs } from '../tools/merge-device-evidence.mjs';

let passed = 0;
let failed = 0;
async function test(name, run) {
  try { await run(); passed++; console.log(`  ok  ${name}`); }
  catch (error) { failed++; console.error(`FAIL  ${name}\n${error.stack}`); }
}
const scratch = mkdtempSync(path.join(os.tmpdir(), 'space-studio-delivery-'));
const root = path.resolve(import.meta.dirname, '..');
const success = (stdout = '') => ({ exitCode: 0, timedOut: false, stdout, stderr: '', durationMs: 1 });
const instrumentation = (method, code = 0) => `OHOS_REPORT_STATUS: class=SpaceStudioRestart\n` +
  `OHOS_REPORT_STATUS: test=${method}\nOHOS_REPORT_STATUS_CODE: 1\n` +
  `OHOS_REPORT_STATUS: test=${method}\nOHOS_REPORT_STATUS_CODE: ${code}\n` +
  `OHOS_REPORT_RESULT: stream=Tests run: 1, Failure: ${code === -2 ? 1 : 0}, Error: ${code === -1 ? 1 : 0}, Pass: ${code === 0 ? 1 : 0}, Ignore: 0\n` +
  `OHOS_REPORT_CODE: ${code < 0 ? -1 : 0}\n`;

function ordinaryInstrumentation(expected, fault = '') {
  let output = '';
  for (const [index, item] of expected.entries()) {
    if (fault === 'missing' && index === 0) continue;
    output += `OHOS_REPORT_STATUS: class=${item.suite}\nOHOS_REPORT_STATUS: numtests=${expected.length}\n` +
      `OHOS_REPORT_STATUS: test=${item.method}\nOHOS_REPORT_STATUS_CODE: ${fault === 'failed' && index === 0 ? -2 : 0}\n`;
    if (fault === 'skipped' && index === 0) output += 'OHOS_REPORT_STATUS: skipReason=ignored in test\n';
  }
  output += `OHOS_REPORT_RESULT: stream=Tests run: ${expected.length}, Failure: ${fault === 'failed' ? 1 : 0}, Error: 0, Pass: ${expected.length - (fault ? 1 : 0)}, Ignore: ${fault === 'skipped' ? 1 : 0}\n`;
  output += `OHOS_REPORT_CODE: ${fault === 'failed' ? -1 : 0}\n`;
  return output;
}

console.log('\nM-07 host delivery tool tests');
try {
  await test('project identity is read from app and module profiles, without hard-coded bundle IDs', () => {
    const metadata = projectMetadata(root);
    assert.equal(metadata.bundleName, JSON.parse(readFileSync(path.join(root, 'AppScope/app.json5'))).app.bundleName);
    assert.equal(metadata.ability, JSON.parse(readFileSync(path.join(root, 'entry/src/main/module.json5'))).module.mainElement);
    assert.ok(metadata.products[0].targetSdkVersion);
  });

  await test('command execution preserves argument boundaries and records both output streams', async () => {
    const argument = 'space $() ; ` Unicode 中文';
    const log = path.join(scratch, 'command.log');
    const result = await runCommand(process.execPath, ['-e', 'console.log(process.argv[1]); console.error("diagnostic")', argument], { log });
    assert.equal(commandSucceeded(result), true);
    assert.equal(result.stdout.trim(), argument);
    assert.equal(result.stderr.trim(), 'diagnostic');
    assert.ok(readFileSync(log, 'utf8').includes(argument));
  });

  await test('nonzero exits, missing executables and command timeouts cannot count as success', async () => {
    assert.equal(commandSucceeded(await runCommand(process.execPath, ['-e', 'process.exit(3)'])), false);
    assert.equal(commandSucceeded(await runCommand(path.join(scratch, 'not-installed.exe'), [])), false);
    const timeout = await runCommand(process.execPath, ['-e', 'setTimeout(() => {}, 10000)'], { timeoutMs: 30 });
    assert.equal(timeout.timedOut, true);
    assert.equal(commandSucceeded(timeout), false);
  });

  await test('suite summaries are counted once, including unlabelled and labelled results', () => {
    const result = parseSuiteCounts('  ok  something\n27 passed, 0 failed\nM-01: 15 passed, 0 failed\nCanvas: 12 passed, 1 failed\n');
    assert.equal(result.passed, 54);
    assert.equal(result.failed, 1);
    assert.equal(result.suites.length, 3);
    assert.equal(parseSuiteCounts('BUILD SUCCESSFUL').passed, 0);
  });

  await test('build CLI forwards the requested ohosTest module and preserves the default target', () => {
    assert.deepEqual(buildProjectArgs(['build']), { module: 'entry@default', build_mode: 'debug', clean: false });
    assert.deepEqual(buildProjectArgs(['build', '--module', 'entry@ohosTest', '--mode', 'release', '--clean', '--log', 'a path.log']),
      { module: 'entry@ohosTest', build_mode: 'release', clean: true, log_path: 'a path.log' });
    assert.throws(() => buildProjectArgs(['build', '--module']));
    assert.throws(() => buildProjectArgs(['build', '--module', 'entry;danger']));
  });

  await test('ordinary device tests are discovered from real suites and keep skip/error outcomes separate from pass', () => {
    const expected = discoverDeviceTests();
    assert.ok(expected.length >= 16);
    assert.equal(expected.some((test) => test.suite === 'SpaceStudioRestart'), false);
    assert.equal(new Set(expected.map((test) => test.suite)).size, 4);
    const output = ordinaryInstrumentation(expected);
    const evaluation = evaluateDeviceRun(success(output), expected);
    assert.equal(evaluation.status, 'PASSED');
    assert.equal(evaluation.passed, expected.length);
    const cases = ordinaryCaseEvidence(evaluation, ['test.log']);
    assert.equal(cases.find((test) => test.id === 'TC-011').status, 'NOT_RUN');
    assert.ok(cases.filter((test) => test.id !== 'TC-011').every((test) => test.status === 'PASSED'));
    for (const fault of ['missing', 'failed', 'skipped']) assert.equal(evaluateDeviceRun(success(ordinaryInstrumentation(expected, fault)), expected).status, 'FAILED');
    assert.equal(evaluateDeviceRun(success('transport completed successfully'), expected).status, 'FAILED');
    const skipped = instrumentationResults(ordinaryInstrumentation(expected, 'skipped'));
    assert.equal(skipped.results[0].status, 'SKIPPED');
    assert.equal(skipped.reportCode, 0);
    assert.equal(parseDeviceArgs(['--device', 'emulator-1', '--run']).execute, true);
    assert.throws(() => parseDeviceArgs(['--device', 'x;wrong']));
  });

  await test('CLI arguments require explicit safe device IDs and distinguish execution from a dry run', () => {
    assert.equal(parseRestartArgs(['--device', '127.0.0.1:5555']).execute, false);
    assert.equal(parseRestartArgs(['--device', 'emulator-1', '--run']).execute, true);
    for (const args of [[], ['--device', 'bad;command'], ['--device', 'd', '--run-tag', 'x'.repeat(33)],
      ['--device', 'd', '--timeout', 'no'], ['--device', 'd', '--unknown']]) assert.throws(() => parseRestartArgs(args));
    assert.throws(() => assertSafeToken('a b', 'id'));
    assert.equal(parseVerifyArgs(['--no-build', '--strict']).build, false);
    assert.throws(() => parseVerifyArgs(['--output']));
    assert.throws(() => parseVerifyArgs(['--unknown']));
  });

  await test('restart commands use actual module metadata and three independent runner invocations without installation', () => {
    const commands = stageCommands({ bundleName: 'com.example.test', ability: 'Main' }, 'entry_test', 'device-1', 'run1', 120000);
    assert.equal(commands.length, 3);
    const [a, b, c] = commands;
    assert.deepEqual(commands.map((entry) => entry.phase), ['A', 'B', 'C']);
    assert.ok(a.args.includes('SpaceStudioRestart#phaseA_create'));
    assert.ok(b.args.includes('SpaceStudioRestart#phaseB_verify_update'));
    assert.ok(c.args.includes('SpaceStudioRestart#phaseC_verify'));
    assert.ok(a.args.includes('/ets/testrunner/OpenHarmonyTestRunner'));
    assert.ok(a.args.includes('com.example.test'));
    assert.ok(a.args.includes('entry_test'));
    assert.equal(commands.some((entry) => entry.args.some((argument) => /^(?:uninstall|install|clear)$/.test(argument))), false);
  });

  await test('a transport success or unrelated test pass is insufficient for a restart phase', () => {
    assert.equal(phaseSucceeded(success('start ability successfully.'), 'A'), false);
    assert.equal(phaseSucceeded(success(instrumentation('another_test')), 'A'), false);
    assert.equal(phaseSucceeded(success(instrumentation('phaseA_create', -2)), 'A'), false);
    assert.equal(phaseSucceeded(success(instrumentation('phaseA_create').replace(/OHOS_REPORT_RESULT:.*\nOHOS_REPORT_CODE:.*\n/, '')), 'A'), false);
    assert.equal(phaseSucceeded(success(instrumentation('phaseA_create')), 'A'), true);
    assert.equal(phaseSucceeded({ ...success(instrumentation('phaseA_create')), timedOut: true }, 'A'), false);
  });

  await test('the host fixture covers both templates, all six item types and only the intended update', () => {
    const fixture = expectedLayouts('run');
    assert.equal(fixture.before.length, 3);
    assert.equal(new Set(fixture.before.map((plan) => plan.templateId)).size, 2);
    assert.equal(new Set(fixture.before.flatMap((plan) => plan.items.map((item) => item.typeId))).size, 6);
    assert.equal(fixture.before[0].items[0].rotation, 90);
    assert.equal(fixture.targetAfter.rotation, 180);
    assert.equal(fixture.targetAfter.scale, 1.2);
  });

  await test('complete committed fixtures are matched to their run tag rather than stale log lines', () => {
    const plans = expectedLayouts('current').before.map((plan, index) => ({ ...plan, id: `id-${index}`,
      createdAt: '2026-11-09T00:00:00.000Z', updatedAt: '2026-11-09T00:00:00.000Z' }));
    const good = `prefix STUDIO_RESTART_FIXTURE:${JSON.stringify(plans)}`;
    assert.deepEqual(fixtureFromLogs(good, 'current'), plans);
    assert.equal(fixtureFromLogs(good, 'old'), undefined);
    assert.equal(fixtureFromLogs('STUDIO_RESTART_FIXTURE:{broken', 'current'), undefined);
    assert.equal(fixtureFromLogs('STUDIO_RESTART_FIXTURE:[{}]', 'current'), undefined);
  });

  await test('device reports reject fabricated passes, missing evidence and incomplete restart phases', () => {
    const log = path.join(scratch, 'evidence.log');
    writeFileSync(log, 'verified test log\n');
    const valid = { schemaVersion: 1, device: { id: 'device' }, cases: [{ id: 'TC-009', status: 'PASSED', evidence: [log] }] };
    assert.equal(validateDeviceEvidence(valid, root), valid);
    assert.throws(() => validateDeviceEvidence({ ...valid, cases: [{ id: 'TC-009', status: 'PASSED', evidence: [] }] }, root));
    assert.throws(() => validateDeviceEvidence({ ...valid, cases: [{ id: 'TC-011', status: 'PASSED', evidence: [log] }] }, root));
    assert.throws(() => validateDeviceEvidence({ ...valid, cases: [...valid.cases, ...valid.cases] }, root));
    assert.throws(() => validateDeviceEvidence({ ...valid, cases: [{ id: 'TC-013', status: 'PASSED', evidence: [log] }] }, root));
    const restart = { id: 'TC-011', status: 'PASSED', evidence: [log],
      phases: ['A', 'B', 'C'].map((phase) => ({ phase, status: 'PASSED' })),
      forceStops: [1, 2].map(() => ({ status: 'PASSED', exitCode: 0 })) };
    assert.doesNotThrow(() => validateDeviceEvidence({ ...valid, cases: [restart] }, root));
  });

  await test('host logic passing leaves device acceptance incomplete and keeps all twelve responsibility slots', () => {
    const cases = buildCaseResults(true, 'domain.log');
    assert.equal(cases.length, TEST_CASES.length);
    assert.equal(cases.filter((entry) => entry.hostStatus === 'PASSED').length, 12);
    assert.ok(cases.every((entry) => entry.deviceStatus === 'NOT_RUN' && entry.status === 'INCOMPLETE'));
    assert.ok(cases.every((entry) => entry.ownerName === '' && entry.githubAccount === ''));
    const evidence = { cases: [{ id: 'TC-009', status: 'SKIPPED' }] };
    assert.equal(buildCaseResults(true, 'domain.log', evidence).find((entry) => entry.id === 'TC-009').status, 'INCOMPLETE');
  });

  await test('ordinary and restart evidence merge only for the same device and never hide conflicting outcomes', () => {
    const log = path.join(scratch, 'merged-evidence.log');
    writeFileSync(log, 'actual evidence placeholder owned by this unit test');
    const ordinary = { schemaVersion: 1, device: { id: 'same-device' },
      cases: TEST_CASES.map((item) => ({ id: item.id, status: item.id === 'TC-011' ? 'NOT_RUN' : 'PASSED', evidence: [log] })) };
    const restart = { schemaVersion: 1, device: { id: 'same-device' }, cases: [{ id: 'TC-011', status: 'PASSED', evidence: [log],
      phases: ['A', 'B', 'C'].map((phase) => ({ phase, status: 'PASSED' })),
      forceStops: [1, 2].map(() => ({ exitCode: 0, status: 'PASSED' })) }] };
    const merged = mergeDeviceEvidence(ordinary, restart, root);
    assert.equal(merged.status, 'PASSED');
    assert.equal(merged.cases.length, 12);
    assert.equal(ordinary.cases.find((entry) => entry.id === 'TC-011').status, 'NOT_RUN');
    assert.throws(() => mergeDeviceEvidence(ordinary, { ...restart, device: { id: 'another-device' } }, root));
    const failed = { ...ordinary, cases: ordinary.cases.map((entry) => entry.id === 'TC-011' ? { ...entry, status: 'FAILED' } : entry) };
    assert.throws(() => mergeDeviceEvidence(failed, restart, root));
    assert.throws(() => parseMergeArgs(['--ordinary', 'one.json']));
    assert.equal(parseMergeArgs(['--ordinary', 'one.json', '--restart', 'two.json', '--output', 'three.json']).output, 'three.json');
  });

  await test('the restart coordinator requires three passing phases, two stopped processes and a complete fixture', async () => {
    const { mkdirSync } = await import('node:fs');
    const device = 'simulated-device';
    const tag = 'host-restart-test';
    const fixture = expectedLayouts(tag).before.map((plan, index) => ({ ...plan, id: `id-${index}`,
      createdAt: '2026-11-09T00:00:00.000Z', updatedAt: '2026-11-09T00:00:00.000Z' }));
    function transport(fault = '') {
      let currentPid = '';
      let nextPid = 100;
      const calls = [];
      return { calls, execute: async (file, args, options) => {
        calls.push(args);
        let output = '';
        if (args.includes('param')) output = 'test-model';
        else if (args.includes('pidof')) output = currentPid;
        else if (args.includes('start')) { currentPid = String(++nextPid); output = 'start ability successfully.'; }
        else if (args.includes('force-stop')) {
          if (fault !== 'stop-did-not-stop') currentPid = '';
          output = 'force stop process successfully.';
        } else if (args.includes('test')) {
          const phase = args[args.indexOf('phase') + 1];
          const method = { A: 'phaseA_create', B: 'phaseB_verify_update', C: 'phaseC_verify' }[phase];
          output = instrumentation(method, fault === `phase-${phase}` ? -2 : 0);
        } else if (args.includes('hilog') && fault !== 'missing-fixture') {
          output = `STUDIO_RESTART_FIXTURE:${JSON.stringify(fixture)}\n`;
        }
        mkdirSync(path.dirname(options.log), { recursive: true });
        writeFileSync(options.log, output);
        return success(output);
      } };
    }
    const complete = transport();
    const result = await runRestart({ execute: true, device, runTag: tag, hdc: process.execPath,
      timeoutMs: 1000, output: path.join(scratch, 'restart-success') }, complete.execute);
    assert.equal(result.exitCode, 0);
    assert.equal(result.evidence.status, 'PASSED');
    assert.deepEqual(result.evidence.phases.map((phase) => phase.status), ['PASSED', 'PASSED', 'PASSED']);
    assert.equal(result.evidence.forceStops.length, 2);
    assert.ok(result.evidence.forceStops.every((stop) => stop.stoppedPids.length === 0 && stop.restartedPids.length > 0));
    assert.doesNotThrow(() => validateDeviceEvidence(JSON.parse(readFileSync(path.join(result.directory, 'device-evidence.json'))), root));
    assert.equal(complete.calls.some((args) => args.some((argument) => ['uninstall', 'install', 'clear'].includes(argument))), false);
    for (const fault of ['stop-did-not-stop', 'phase-B', 'missing-fixture']) {
      const fake = transport(fault);
      const failedRun = await runRestart({ execute: true, device, runTag: tag, hdc: process.execPath,
        timeoutMs: 1000, output: path.join(scratch, `restart-${fault}`) }, fake.execute);
      assert.equal(failedRun.exitCode, 1, fault);
      assert.equal(failedRun.evidence.status, 'FAILED', fault);
      if (fault !== 'missing-fixture') assert.equal(failedRun.evidence.phases.some((phase) => phase.phase === 'C'), false);
    }
  });

  await test('the ordinary runner persists per-case instrumentation and accepts only current-run performance logs', async () => {
    const { mkdirSync } = await import('node:fs');
    const expected = discoverDeviceTests();
    const calls = [];
    const logOptions = [];
    let currentTag = '';
    const execute = async (file, args, options) => {
      calls.push(args);
      if (args.includes('hilog')) logOptions.push({ args, stream: options.stream });
      let output = 'test-device';
      if (args.includes('test')) {
        currentTag = args[args.indexOf('runTag') + 1];
        output = ordinaryInstrumentation(expected);
      } else if (args.includes('hilog')) {
        output = 'STUDIO_PERFORMANCE:' + JSON.stringify({ runTag: 'old-run', itemCount: 30 }) + '\n' +
          'STUDIO_PERFORMANCE:' + JSON.stringify({ runTag: currentTag, itemCount: 30, scope: 'domain' }) + '\n' +
          'STUDIO_UI_PERFORMANCE:' + JSON.stringify({ runTag: currentTag, itemCount: 30, scope: 'draw' });
      }
      mkdirSync(path.dirname(options.log), { recursive: true });
      writeFileSync(options.log, output);
      return success(output);
    };
    const result = await runDeviceTests({ execute: true, device: 'simulated-device', timeoutMs: 1000,
      hdc: process.execPath, output: path.join(scratch, 'ordinary-success') }, execute);
    assert.equal(result.exitCode, 0);
    assert.equal(result.report.status, 'PASSED');
    assert.equal(result.report.performance.length, 2);
    assert.ok(result.report.performance.every((metric) => metric.runTag === currentTag));
    const evidence = JSON.parse(readFileSync(path.join(result.directory, 'evidence.json')));
    assert.equal(evidence.cases.length, 12);
    assert.equal(evidence.cases.find((test) => test.id === 'TC-011').status, 'NOT_RUN');
    assert.doesNotThrow(() => validateDeviceEvidence(evidence, root));
    assert.equal(calls.some((args) => args.some((argument) => ['install', 'uninstall', 'clear'].includes(argument))), false);
    assert.equal(logOptions.length, 1);
    assert.equal(logOptions[0].stream, false);
    assert.deepEqual(logOptions[0].args.slice(-4), ['hilog', '-x', '-T', 'STUDIO_TEST']);
  });

  await test('verification persists truthful JSON and Markdown, rejects missing BUILD SUCCESSFUL and retains skipped status', async () => {
    const execute = async (file, args, options) => {
      const output = args.includes('tests/run-domain-tests.mjs') ? '138 passed, 0 failed\n' :
        args.includes('tools/deveco-mcp.mjs') ? 'BUILD SUCCESSFUL\n' : args[0] === 'rev-parse' ? 'commit123\n' : '';
      if (options?.log) writeFileSync(options.log, output);
      return success(output);
    };
    // The command mock must own log directory creation, just as runCommand does.
    const { mkdirSync } = await import('node:fs');
    const logging = async (file, args, options) => {
      if (options?.log) mkdirSync(path.dirname(options.log), { recursive: true });
      return execute(file, args, options);
    };
    const first = await verify({ build: false, strict: true, output: path.join(scratch, 'verify-skip') }, logging);
    assert.equal(first.exitCode, 2);
    assert.equal(first.report.status, 'INCOMPLETE');
    assert.equal(first.report.checks.find((check) => check.id === 'sdk-build').status, 'SKIPPED');
    assert.equal(JSON.parse(readFileSync(path.join(first.directory, 'report.json'))).domainTests.passed, 138);
    assert.ok(readFileSync(path.join(first.directory, 'report.md'), 'utf8').includes('NOT_RUN'));
    const second = await verify({ build: true, output: path.join(scratch, 'verify-build') }, logging);
    assert.equal(second.report.hostStatus, 'PASSED');
    assert.equal(second.report.status, 'INCOMPLETE');
    const broken = await verify({ build: true, output: path.join(scratch, 'verify-failed') }, async (file, args, options) => {
      const value = await logging(file, args, options);
      return args.includes('tools/deveco-mcp.mjs') ? success('Build returned without a success marker') : value;
    });
    assert.equal(broken.exitCode, 1);
    assert.equal(broken.report.status, 'FAILED');
    assert.ok(reportMarkdown(broken.report).includes('FAILED'));
  });
} finally {
  // Only the exact temporary directory created by this test is removed.
  assert.equal(path.dirname(scratch), os.tmpdir());
  assert.ok(path.basename(scratch).startsWith('space-studio-delivery-'));
  rmSync(scratch, { recursive: true, force: true });
}

console.log(`Delivery tools: ${passed} passed, ${failed} failed`);
if (failed) process.exitCode = 1;

#!/usr/bin/env node
import path from 'node:path';
import { existsSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { DEFAULT_HDC, assertSafeToken, commandSucceeded, instrumentationResults, projectMetadata, readJson5,
  runCommand, writeJson } from './test-support.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const PHASE_METHODS = { A: 'phaseA_create', B: 'phaseB_verify_update', C: 'phaseC_verify' };

export function parseRestartArgs(argv) {
  const options = { execute: false, timeoutMs: 180000 };
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--run') options.execute = true;
    else if (flag === '--dry-run') options.execute = false;
    else if (flag === '--help') options.help = true;
    else if (['--device', '--output', '--run-tag', '--hdc', '--timeout'].includes(flag)) {
      const value = argv[++i];
      if (!value || value.startsWith('--')) throw new Error(`Missing value: ${flag}`);
      if (flag === '--timeout') options.timeoutMs = Number(value);
      else options[{ '--device': 'device', '--output': 'output', '--run-tag': 'runTag', '--hdc': 'hdc' }[flag]] = value;
    } else throw new Error(`Unknown option: ${flag}`);
  }
  if (options.help) return options;
  assertSafeToken(options.device, '--device');
  if (options.runTag && !/^[A-Za-z0-9_-]{1,28}$/.test(options.runTag)) throw new Error('--run-tag must be a safe ID of at most 28 characters (plan names add two)');
  if (!Number.isInteger(options.timeoutMs) || options.timeoutMs < 1000 || options.timeoutMs > 900000) throw new Error('--timeout must be 1000..900000 ms');
  return options;
}

export function expectedLayouts(tag) {
  const item = (typeId, x, y, baseWidth, baseHeight, scale = 1, rotation = 0) =>
    ({ typeId, x, y, baseWidth, baseHeight, scale, rotation });
  return {
    schemaVersion: 1, runTag: tag, updateTargetIndex: 0,
    before: [
      { name: `${tag}-0`, templateId: 'dorm', items: [item('bed', 300, 200, 120, 200, 1.1, 90)] },
      { name: `${tag}-1`, templateId: 'booth', items: [item('desk', 200, 150, 120, 60),
        item('chair', 200, 150, 50, 50), item('cabinet', 200, 150, 90, 50)] },
      { name: `${tag}-2`, templateId: 'dorm', items: [item('display', 300, 200, 100, 45), item('plant', 300, 200, 50, 50)] },
    ],
    targetAfter: item('bed', 300, 200, 120, 200, 1.2, 180),
  };
}

/** Interpret complete Hypium instrumentation events, not hdc's transport exit alone. */
export function phaseSucceeded(result, phase) {
  if (!commandSucceeded(result)) return false;
  const parsed = instrumentationResults(result.stdout + '\n' + result.stderr);
  return parsed.finished && parsed.reportCode === 0 && parsed.summary.total === 1 && parsed.summary.passed === 1 &&
    parsed.summary.failure === 0 && parsed.summary.error === 0 && parsed.summary.ignored === 0 && parsed.summary.skipped === 0 &&
    parsed.results.some((test) => test.suite === 'SpaceStudioRestart' && test.method === PHASE_METHODS[phase] && test.status === 'PASSED') &&
    parsed.results.every((test) => test.status === 'PASSED');
}

export function fixtureFromLogs(output, tag) {
  for (const line of output.split(/\r?\n/).reverse()) {
    const marker = line.indexOf('STUDIO_RESTART_FIXTURE:');
    if (marker < 0) continue;
    try {
      const fixture = JSON.parse(line.substring(marker + 'STUDIO_RESTART_FIXTURE:'.length).trim());
      const plans = Array.isArray(fixture) ? fixture : fixture.plans;
      if (!Array.isArray(plans) || plans.length !== 3 ||
        !plans.every((plan, index) => plan.name === `${tag}-${index}` && typeof plan.id === 'string' &&
          typeof plan.createdAt === 'string' && typeof plan.updatedAt === 'string' && Array.isArray(plan.items))) continue;
      return plans;
    } catch { /* Ignore unrelated or truncated log records; no evidence means incomplete. */ }
  }
  return undefined;
}

export function stageCommands(metadata, testModule, device, tag, timeoutMs) {
  const prefix = ['-t', device, 'shell'];
  return Object.entries(PHASE_METHODS).map(([phase, method]) => ({ phase,
    args: [...prefix, 'aa', 'test', '-b', metadata.bundleName, '-m', testModule,
      '-s', 'unittest', '/ets/testrunner/OpenHarmonyTestRunner', '-s', 'class', `SpaceStudioRestart#${method}`,
      '-s', 'phase', phase, '-s', 'runTag', tag, '-s', 'timeout', String(timeoutMs)] }));
}

function pids(result) {
  if (!commandSucceeded(result) || !/^\s*(?:\d+\s*)*$/.test(result.stdout)) throw new Error('Cannot confirm process IDs from pidof output');
  return result.stdout.trim().split(/\s+/).filter(Boolean);
}

export async function runRestart(options, execute = runCommand) {
  const metadata = projectMetadata(root);
  const testProfile = path.join(root, 'entry', 'src', 'ohosTest', 'module.json5');
  if (!existsSync(testProfile)) throw new Error('Missing ohosTest module.json5; build and install the device test HAP first');
  const testModule = readJson5(testProfile).module.name;
  assertSafeToken(testModule, 'test module');
  const tag = options.runTag || `m07-${Date.now().toString(36)}-${process.pid.toString(36)}`;
  if (tag.length > 28) throw new Error('Generated run tag exceeds the device fixture limit');
  const directory = path.resolve(root, options.output || path.join('artifacts', 'restart', tag));
  const relative = (file) => path.relative(root, file).replaceAll('\\', '/');
  const hdc = options.hdc || process.env.HDC_PATH || DEFAULT_HDC;
  const commands = stageCommands(metadata, testModule, options.device, tag, options.timeoutMs);
  const evidence = { schemaVersion: 1, runTag: tag, startedAt: new Date().toISOString(),
    device: { id: options.device }, project: metadata, status: 'NOT_RUN', phases: [], forceStops: [], commands,
    fixture: relative(path.join(directory, 'expected-layouts.json')),
    preparation: 'Main HAP and test HAP must already be installed; this script never installs, uninstalls or clears application data.' };
  writeJson(path.join(directory, 'expected-layouts.json'), expectedLayouts(tag));
  const record = () => writeJson(path.join(directory, 'restart.json'), evidence);
  record();
  if (!options.execute) {
    process.stdout.write(JSON.stringify(evidence, null, 2) + '\nDry run only. Supply --run to execute on the explicit device.\n');
    return { evidence, directory, exitCode: 0 };
  }
  if (!existsSync(hdc)) throw new Error(`hdc not found: ${hdc}`);
  const prefix = ['-t', options.device, 'shell'];
  const call = (name, args, stream = true) => execute(hdc, args, { cwd: root, log: path.join(directory, `${name}.log`),
    timeoutMs: options.timeoutMs + 30000, stream });
  try {
    for (const [property, query] of [['model', 'const.product.model'], ['system', 'const.ohos.fullname']]) {
      const result = await call(`device-${property}`, [...prefix, 'param', 'get', query]);
      evidence.device[property] = commandSucceeded(result) ? result.stdout.trim() : 'UNKNOWN';
    }
    const initial = await call('initial-start', [...prefix, 'aa', 'start', '-a', metadata.ability, '-b', metadata.bundleName]);
    if (!commandSucceeded(initial) || !/success/i.test(initial.stdout) || /fail|error:/i.test(initial.stdout)) throw new Error('Initial app launch failed');
    for (let index = 0; index < commands.length; index++) {
      const command = commands[index];
      const result = await call(`phase-${command.phase}`, command.args);
      const phase = { phase: command.phase, method: PHASE_METHODS[command.phase],
        status: result.timedOut ? 'TIMEOUT' : phaseSucceeded(result, command.phase) ? 'PASSED' : 'FAILED',
        exitCode: result.exitCode, durationMs: result.durationMs,
        evidence: [relative(path.join(directory, `phase-${command.phase}.log`))] };
      evidence.phases.push(phase);
      // Dump (not follow) hilog for the complete original plan fixture and test diagnostics.
      const logs = await call(`phase-${command.phase}-hilog`, [...prefix, 'hilog', '-x', '-T', 'STUDIO_TEST'], false);
      phase.evidence.push(relative(path.join(directory, `phase-${command.phase}-hilog.log`)));
      if (command.phase === 'A') {
        const fixture = fixtureFromLogs(result.stdout + '\n' + logs.stdout, tag);
        if (fixture) {
          writeJson(path.join(directory, 'committed-plans.json'), fixture);
          evidence.committedFixture = relative(path.join(directory, 'committed-plans.json'));
        }
      }
      record();
      if (phase.status !== 'PASSED') throw new Error(`Restart phase ${command.phase} did not complete successfully`);
      if (index === commands.length - 1) break;
      const before = pids(await call(`before-stop-${index + 1}`, [...prefix, 'pidof', metadata.bundleName]));
      const stopped = await call(`force-stop-${index + 1}`, [...prefix, 'aa', 'force-stop', metadata.bundleName]);
      const after = pids(await call(`after-stop-${index + 1}`, [...prefix, 'pidof', metadata.bundleName]));
      const stop = { afterPhase: command.phase, exitCode: stopped.exitCode, previousPids: before, stoppedPids: after,
        status: commandSucceeded(stopped) && /success/i.test(stopped.stdout) && !/fail|error:/i.test(stopped.stdout) &&
          before.length > 0 && after.length === 0 ? 'PASSED' : 'FAILED',
        evidence: [relative(path.join(directory, `force-stop-${index + 1}.log`)),
          relative(path.join(directory, `before-stop-${index + 1}.log`)), relative(path.join(directory, `after-stop-${index + 1}.log`))] };
      evidence.forceStops.push(stop);
      record();
      if (stop.status !== 'PASSED') throw new Error('Force-stop failed or stopped process could not be confirmed');
      const restarted = await call(`restart-${index + 1}`, [...prefix, 'aa', 'start', '-a', metadata.ability, '-b', metadata.bundleName]);
      const next = pids(await call(`after-start-${index + 1}`, [...prefix, 'pidof', metadata.bundleName]));
      stop.restartedPids = next;
      if (!commandSucceeded(restarted) || !/success/i.test(restarted.stdout) ||
        next.length === 0 || next.some((pid) => before.includes(pid))) throw new Error('A fresh app process could not be confirmed');
      record();
    }
    if (!evidence.committedFixture) throw new Error('Phase A complete fixture was not found in logs; recovery evidence is incomplete');
    evidence.status = 'PASSED';
  } catch (error) {
    evidence.status = 'FAILED';
    evidence.error = error.message;
  }
  evidence.finishedAt = new Date().toISOString();
  record();
  const files = evidence.phases.flatMap((phase) => phase.evidence).concat(evidence.forceStops.flatMap((stop) => stop.evidence));
  if (evidence.committedFixture) files.push(evidence.committedFixture);
  const deviceEvidence = { schemaVersion: 1, device: evidence.device, cases: [{ id: 'TC-011',
    status: evidence.status, phases: evidence.phases, forceStops: evidence.forceStops,
    evidence: [relative(path.join(directory, 'restart.json')), ...files] }] };
  writeJson(path.join(directory, 'device-evidence.json'), deviceEvidence);
  writeFileSync(path.join(directory, 'restart.md'), `# TC-011 三阶段真实进程恢复\n\n` +
    `- 执行标识：${tag}\n- 设备：${options.device}\n- 结果：${evidence.status}\n` +
    `- 应用：${metadata.bundleName} / ${metadata.ability}\n- 测试模块：${testModule}\n` +
    `- 已完成阶段：${evidence.phases.map((phase) => `${phase.phase}=${phase.status}`).join(', ')}\n` +
    `- 强停：${evidence.forceStops.map((stop) => stop.status).join(', ')}\n` +
    `- 完整记录：restart.json\n- 预期布局：expected-layouts.json\n` +
    `- 提交后完整方案：${evidence.committedFixture || '未取得'}\n` +
    `${evidence.error ? `- 失败原因：${evidence.error}\n` : ''}\n` +
    `本脚本不安装、不卸载、不清除应用数据。只有三阶段、两次强停和完整方案证据全部成立才记通过。\n`, 'utf8');
  process.stdout.write(`\n[restart] ${evidence.status}\n${directory}\n`);
  return { evidence, directory, exitCode: evidence.status === 'PASSED' ? 0 : 1 };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseRestartArgs(process.argv.slice(2));
    if (options.help) console.log('node tools/restart-recovery.mjs --device <ID> [--run] [--run-tag <safe-id>] [--output <dir>] [--hdc <exe>] [--timeout <ms>]\n' +
      'Default is a dry run; --run executes A → verified force-stop/start → B → verified force-stop/start → C.\n' +
      'Install compatible main/test HAPs once before running. No install, uninstall or clear-data is performed.');
    else process.exitCode = (await runRestart(options)).exitCode;
  } catch (error) { console.error(error.stack); process.exitCode = 1; }
}

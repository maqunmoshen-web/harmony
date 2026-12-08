#!/usr/bin/env node
import path from 'node:path';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { DEFAULT_HDC, TEST_CASES, assertSafeToken, commandSucceeded, instrumentationResults,
  projectMetadata, readJson5, runCommand, writeJson } from './test-support.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TEST_FILES = ['Core.test.ets', 'Repository.test.ets', 'Flow.test.ets', 'Performance.test.ets'];

export function discoverDeviceTests(projectRoot = root) {
  const tests = [];
  for (const file of TEST_FILES) {
    const relative = `entry/src/ohosTest/ets/test/${file}`;
    const source = readFileSync(path.join(projectRoot, relative), 'utf8');
    const suite = /describe\('([^']+)'/.exec(source)?.[1];
    if (!suite) throw new Error(`No suite found in ${relative}`);
    for (const method of source.matchAll(/\bit\('([^']+)'/g)) {
      const match = /^(TC|NFR)(\d{3})_/.exec(method[1]);
      if (!match) throw new Error(`Missing TC/NFR prefix: ${method[1]}`);
      tests.push({ suite, method: method[1], requirement: `${match[1]}-${match[2]}`, source: relative });
    }
  }
  if (!tests.length || new Set(tests.map((test) => `${test.suite}#${test.method}`)).size !== tests.length) {
    throw new Error('Device test discovery found no tests or duplicate names');
  }
  return tests;
}

export function parseDeviceArgs(argv) {
  const options = { execute: false, timeoutMs: 300000 };
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--run') options.execute = true;
    else if (flag === '--dry-run') options.execute = false;
    else if (flag === '--help') options.help = true;
    else if (['--device', '--output', '--hdc', '--timeout'].includes(flag)) {
      const value = argv[++i];
      if (!value || value.startsWith('--')) throw new Error(`Missing value: ${flag}`);
      if (flag === '--timeout') options.timeoutMs = Number(value);
      else options[{ '--device': 'device', '--output': 'output', '--hdc': 'hdc' }[flag]] = value;
    } else throw new Error(`Unknown option: ${flag}`);
  }
  if (options.help) return options;
  assertSafeToken(options.device, '--device');
  if (!Number.isInteger(options.timeoutMs) || options.timeoutMs < 1000 || options.timeoutMs > 1800000) {
    throw new Error('--timeout must be 1000..1800000 ms');
  }
  return options;
}

export function evaluateDeviceRun(result, expected) {
  const parsed = instrumentationResults(result.stdout + '\n' + result.stderr);
  const methods = expected.map((test) => {
    const records = parsed.results.filter((record) => record.suite === test.suite && record.method === test.method);
    const record = records.find((entry) => entry.status !== 'PASSED') || records.at(-1);
    return { ...test, status: result.timedOut ? 'TIMEOUT' : record?.status || 'NOT_RUN' };
  });
  const unexpected = parsed.results.filter((entry) => !expected.some((test) => test.suite === entry.suite && test.method === entry.method));
  const valid = commandSucceeded(result) && parsed.finished && parsed.reportCode === 0 &&
    parsed.summary.total === expected.length && parsed.summary.passed === expected.length &&
    parsed.summary.failure === 0 && parsed.summary.error === 0 && parsed.summary.ignored === 0 && parsed.summary.skipped === 0 &&
    methods.every((test) => test.status === 'PASSED') &&
    !unexpected.some((test) => test.status !== 'PASSED') && (parsed.total === undefined || parsed.total === expected.length);
  return { status: valid ? 'PASSED' : result.timedOut ? 'TIMEOUT' : 'FAILED',
    finished: parsed.finished, expectedCount: expected.length, reportedCount: parsed.total,
    passed: methods.filter((test) => test.status === 'PASSED').length,
    failed: methods.filter((test) => test.status === 'FAILED').length,
    notRun: methods.filter((test) => test.status === 'NOT_RUN').length, methods, unexpected };
}

export function ordinaryCaseEvidence(evaluation, files) {
  return TEST_CASES.map((item) => {
    const methods = evaluation.methods.filter((method) => method.requirement === item.id);
    let status = 'NOT_RUN';
    if (methods.length > 0) {
      status = methods.some((method) => method.status === 'TIMEOUT') ? 'TIMEOUT' :
        methods.some((method) => method.status === 'FAILED') ? 'FAILED' :
        methods.some((method) => method.status === 'SKIPPED') ? 'SKIPPED' :
        methods.every((method) => method.status === 'PASSED') && evaluation.finished && evaluation.status === 'PASSED' ? 'PASSED' : 'NOT_RUN';
    }
    return { id: item.id, status, methods, evidence: methods.length > 0 ? files : [] };
  });
}

function performanceFromLogs(output, tag) {
  const markers = ['STUDIO_PERFORMANCE:', 'STUDIO_RENDER_PERFORMANCE:', 'STUDIO_UI_PERFORMANCE:'];
  const metrics = [];
  for (const line of output.split(/\r?\n/)) {
    for (const marker of markers) {
      const index = line.indexOf(marker);
      if (index < 0) continue;
      try {
        const metric = JSON.parse(line.substring(index + marker.length).trim());
        if (metric.runTag === tag) metrics.push({ marker, ...metric });
      } catch { /* Truncated or stale logs aren't measurements for this run. */ }
    }
  }
  return metrics;
}

export async function runDeviceTests(options, execute = runCommand) {
  const project = projectMetadata(root);
  const expected = discoverDeviceTests();
  const module = readJson5(path.join(root, 'entry/src/ohosTest/module.json5')).module.name;
  assertSafeToken(module, 'test module');
  const tag = `m07-device-${Date.now().toString(36)}`;
  const directory = path.resolve(root, options.output || path.join('artifacts/device', tag));
  const relative = (file) => path.relative(root, file).replaceAll('\\', '/');
  const hdc = options.hdc || process.env.HDC_PATH || DEFAULT_HDC;
  const prefix = ['-t', options.device, 'shell'];
  const args = [...prefix, 'aa', 'test', '-b', project.bundleName, '-m', module,
    '-s', 'unittest', '/ets/testrunner/OpenHarmonyTestRunner', '-s', 'runTag', tag, '-s', 'timeout', String(options.timeoutMs)];
  const report = { schemaVersion: 1, runTag: tag, startedAt: new Date().toISOString(),
    device: { id: options.device }, project, testModule: module, expected, command: [hdc, ...args], status: 'NOT_RUN',
    preparation: 'Build and install main/test HAPs first; this runner never installs, uninstalls or clears data.' };
  writeJson(path.join(directory, 'manifest.json'), report);
  if (!options.execute) {
    console.log(JSON.stringify(report, null, 2) + '\nDry run. Supply --run to execute on the explicit device.');
    return { report, directory, exitCode: 0 };
  }
  if (!existsSync(hdc)) throw new Error(`hdc not found: ${hdc}`);
  const call = (name, command, stream = true) => execute(hdc, command, { cwd: root, log: path.join(directory, `${name}.log`),
    timeoutMs: options.timeoutMs + 30000, stream });
  for (const [property, query] of [['model', 'const.product.model'], ['system', 'const.ohos.fullname']]) {
    const result = await call(`device-${property}`, [...prefix, 'param', 'get', query]);
    report.device[property] = commandSucceeded(result) ? result.stdout.trim() : 'UNKNOWN';
  }
  const result = await call('hypium', args);
  report.evaluation = evaluateDeviceRun(result, expected);
  report.status = report.evaluation.status;
  const logs = await call('hilog', [...prefix, 'hilog', '-x', '-T', 'STUDIO_TEST'], false);
  report.performance = performanceFromLogs(result.stdout + '\n' + logs.stdout, tag);
  report.finishedAt = new Date().toISOString();
  report.evidence = [relative(path.join(directory, 'hypium.log')), relative(path.join(directory, 'hilog.log'))];
  report.cases = ordinaryCaseEvidence(report.evaluation, report.evidence);
  // Device runtime domain timings do not imply end-to-end display feedback time.
  report.performanceScope = 'Use each metric.scope/timer; domain or Canvas draw timings alone do not establish display latency.';
  writeJson(path.join(directory, 'results.json'), report);
  const evidence = { schemaVersion: 1, device: report.device, cases: report.cases,
    performance: report.performance, performanceScope: report.performanceScope };
  writeJson(path.join(directory, 'evidence.json'), evidence);
  writeFileSync(path.join(directory, 'results.md'), `# M-07 设备自动化结果\n\n` +
    `- 设备：${options.device}\n- 型号：${report.device.model}\n- 系统：${report.device.system}\n` +
    `- 结果：${report.status}\n- 预期测试：${expected.length}\n- 实际通过：${report.evaluation.passed}\n` +
    `- 失败：${report.evaluation.failed}\n- 未执行：${report.evaluation.notRun}\n\n` +
    `| 测试 | 追踪 | 状态 |\n| --- | --- | --- |\n` +
    report.evaluation.methods.map((test) => `| ${test.suite}#${test.method} | ${test.requirement} | ${test.status} |`).join('\n') +
    `\n\nTC-011 必须另运行 restart-recovery.mjs 的三阶段真实进程测试。\n\n` +
    `性能原始测量：\n\n\`\`\`json\n${JSON.stringify(report.performance, null, 2)}\n\`\`\`\n\n` +
    `${report.performanceScope}\n`, 'utf8');
  console.log(`\n[device-tests] ${report.status}: ${report.evaluation.passed}/${expected.length}\n${directory}`);
  return { report, directory, exitCode: report.status === 'PASSED' ? 0 : 1 };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseDeviceArgs(process.argv.slice(2));
    if (options.help) console.log('node tools/device-tests.mjs --device <ID> [--run] [--output <dir>] [--hdc <exe>] [--timeout <ms>]\n' +
      'Default is dry run. --run executes ordinary Core/Repository/Flow/Performance Hypium tests.\n' +
      'Every discovered test needs a successful instrumentation completion. TC-011 is separate. No installation or data clearing.');
    else process.exitCode = (await runDeviceTests(options)).exitCode;
  } catch (error) { console.error(error.stack); process.exitCode = 1; }
}

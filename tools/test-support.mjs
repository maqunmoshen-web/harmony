import { spawn } from 'node:child_process';
import { createRequire } from 'node:module';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';

export const DEVECO = process.env.DEVECO_PATH || 'C:\\Program Files\\Huawei\\DevEco Studio';
export const DEFAULT_HDC = path.join(DEVECO, 'sdk', 'default', 'openharmony', 'toolchains', 'hdc.exe');

export function readJson5(filename) {
  const source = readFileSync(filename, 'utf8');
  try { return JSON.parse(source); } catch (error) {
    const require = createRequire(import.meta.url);
    const json5 = path.join(DEVECO, 'tools', 'hvigor', 'hvigor-ohos-plugin', 'node_modules', 'json5');
    if (!existsSync(json5)) throw new Error(`JSON5 parser is unavailable for ${filename}: ${error.message}`);
    return require(json5).parse(source);
  }
}

export function projectMetadata(root) {
  const app = readJson5(path.join(root, 'AppScope', 'app.json5')).app;
  const module = readJson5(path.join(root, 'entry', 'src', 'main', 'module.json5')).module;
  const profile = readJson5(path.join(root, 'build-profile.json5')).app;
  if (!/^[A-Za-z0-9_.]+$/.test(app.bundleName) || !/^[A-Za-z0-9_.]+$/.test(module.mainElement)) {
    throw new Error('Unsafe or missing bundle / Ability identifier in project metadata');
  }
  return {
    bundleName: app.bundleName, ability: module.mainElement, module: module.name,
    versionName: app.versionName, versionCode: app.versionCode,
    products: profile.products.map((product) => ({ name: product.name,
      targetSdkVersion: product.targetSdkVersion, compatibleSdkVersion: product.compatibleSdkVersion })),
  };
}

export function runTag(now = new Date()) {
  return `m07-${now.toISOString().replace(/[^0-9]/g, '')}-${process.pid}`;
}

export function assertSafeToken(value, name) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_.:-]{1,128}$/.test(value)) {
    throw new Error(`${name} must contain only ASCII letters, digits, '.', '_', ':', '-'`);
  }
  return value;
}

export function writeJson(filename, value) {
  mkdirSync(path.dirname(filename), { recursive: true });
  writeFileSync(filename, JSON.stringify(value, null, 2) + '\n', 'utf8');
}

/** No shell is used: executable paths, device IDs and arguments remain separate. */
export function runCommand(file, args, options = {}) {
  return new Promise((resolve) => {
    const startedAt = new Date().toISOString();
    const started = performance.now();
    let stdout = '';
    let stderr = '';
    let timedOut = false;
    let settled = false;
    let timer;
    const child = spawn(file, args, { cwd: options.cwd, windowsHide: true,
      env: { ...process.env, ...options.env }, stdio: ['ignore', 'pipe', 'pipe'] });
    child.stdout.on('data', (data) => { stdout += data; if (options.stream) process.stdout.write(data); });
    child.stderr.on('data', (data) => { stderr += data; if (options.stream) process.stderr.write(data); });
    const complete = (exitCode, error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      const result = { file, args, startedAt, finishedAt: new Date().toISOString(),
        durationMs: Math.round(performance.now() - started), exitCode, timedOut, stdout, stderr,
        ...(error ? { error: error.message } : {}) };
      if (options.log) {
        mkdirSync(path.dirname(options.log), { recursive: true });
        writeFileSync(options.log, JSON.stringify({ ...result, stdout: undefined, stderr: undefined }) +
          '\n\nSTDOUT\n' + stdout + '\nSTDERR\n' + stderr, 'utf8');
      }
      resolve(result);
    };
    child.on('error', (error) => complete(null, error));
    child.on('close', (code) => complete(code));
    timer = setTimeout(() => { timedOut = true; child.kill(); }, options.timeoutMs || 600000);
  });
}

export function commandSucceeded(result) {
  return result.exitCode === 0 && !result.timedOut && !result.error;
}

export function instrumentationResults(output) {
  let suite = '';
  let method = '';
  const results = [];
  let total;
  let summary;
  let reportCode;
  for (const line of output.split(/\r?\n/)) {
    const classMatch = /OHOS_REPORT_STATUS:\s*class=(.*)/.exec(line);
    const testMatch = /OHOS_REPORT_STATUS:\s*test=(.*)/.exec(line);
    const countMatch = /OHOS_REPORT_STATUS:\s*numtests=(\d+)/.exec(line);
    if (classMatch) suite = classMatch[1].trim();
    if (testMatch) method = testMatch[1].trim();
    if (countMatch) total = Number(countMatch[1]);
    const summaryMatch = /OHOS_REPORT_RESULT:\s*stream=Tests run:\s*(\d+), Failure:\s*(\d+), Error:\s*(\d+), Pass:\s*(\d+), Ignore:\s*(\d+)(?:, SkipSpec:\s*(\d+))?/.exec(line);
    if (summaryMatch) summary = { total: Number(summaryMatch[1]), failure: Number(summaryMatch[2]),
      error: Number(summaryMatch[3]), passed: Number(summaryMatch[4]), ignored: Number(summaryMatch[5]),
      skipped: Number(summaryMatch[6] || 0) };
    const reportMatch = /OHOS_REPORT_CODE:\s*(-?\d+)/.exec(line);
    if (reportMatch) reportCode = Number(reportMatch[1]);
    const codeMatch = /OHOS_REPORT_STATUS_CODE:\s*(-?\d+)/.exec(line);
    if (codeMatch && Number(codeMatch[1]) !== 1) {
      const code = Number(codeMatch[1]);
      results.push({ suite, method, code, status: code === 0 ? 'PASSED' : code === -3 ? 'SKIPPED' : 'FAILED' });
    }
    if (/OHOS_REPORT_STATUS:\s*skipReason=\S/.test(line)) {
      const latest = results.at(-1);
      if (latest && latest.suite === suite && latest.method === method) latest.status = 'SKIPPED';
    }
  }
  return { finished: summary !== undefined && reportCode !== undefined, summary, reportCode, total, results };
}

export function parseSuiteCounts(output) {
  const suites = [];
  for (const line of output.split(/\r?\n/)) {
    const match = /^(?:(.+?):\s*)?(\d+) passed, (\d+) failed\s*$/.exec(line.trim());
    if (match) suites.push({ name: match[1] || 'Domain', passed: Number(match[2]), failed: Number(match[3]) });
  }
  return { suites, passed: suites.reduce((total, suite) => total + suite.passed, 0),
    failed: suites.reduce((total, suite) => total + suite.failed, 0) };
}

export const TEST_CASES = [
  ['TC-001', '成员 A', '实例、选中与移动隔离', ['domain', 'editor']],
  ['TC-002', '成员 A', '缩放、旋转与非法值', ['domain', 'editor']],
  ['TC-003', '成员 A', '撤销重做、容量与独立快照', ['editor']],
  ['TC-004', '成员 A', '越界、重叠阈值与唯一冲突对', ['geometry']],
  ['TC-005', '成员 B', '两模板与六种物件目录', ['models']],
  ['TC-006', '成员 B', '多方案完整保存、同名与再次保存', ['persistence', 'integration']],
  ['TC-007', '成员 B', '事务故障、回滚与恢复', ['persistence']],
  ['TC-008', '成员 B', '损坏与未知版本隔离', ['persistence']],
  ['TC-009', '成员 C', '真实页面编辑工具链', ['app-controller', 'page-contract']],
  ['TC-010', '成员 C', '保存名称及 Unicode 边界', ['models', 'app-controller']],
  ['TC-011', '成员 C', '真实进程三阶段恢复', ['persistence', 'integration']],
  ['TC-012', '成员 C', '离开守卫、保存失败留页', ['app-controller']],
].map(([id, owner, title, suites]) => ({ id, owner, title, suites }));

export function validateDeviceEvidence(value, root) {
  if (!value || value.schemaVersion !== 1 || !Array.isArray(value.cases) || !value.device?.id) {
    throw new Error('Device evidence must have schemaVersion=1, device.id and cases[]');
  }
  const seen = new Set();
  for (const entry of value.cases) {
    if (!TEST_CASES.some((item) => item.id === entry.id) || seen.has(entry.id)) {
      throw new Error(`Unknown or duplicate device case: ${entry.id}`);
    }
    seen.add(entry.id);
    if (!['PASSED', 'FAILED', 'NOT_RUN', 'SKIPPED', 'TIMEOUT'].includes(entry.status)) {
      throw new Error(`Unknown test status for ${entry.id}`);
    }
    if (entry.status === 'PASSED') {
      if (!Array.isArray(entry.evidence) || entry.evidence.length === 0 ||
        entry.evidence.some((filename) => !existsSync(path.resolve(root, filename)))) {
        throw new Error(`Passed ${entry.id} must link existing evidence files`);
      }
      if (entry.id === 'TC-011' && (!Array.isArray(entry.phases) ||
        !['A', 'B', 'C'].every((phase) => entry.phases.some((item) => item.phase === phase && item.status === 'PASSED')) ||
        !Array.isArray(entry.forceStops) || entry.forceStops.length !== 2 ||
        entry.forceStops.some((item) => item.exitCode !== 0 || item.status !== 'PASSED'))) {
        throw new Error('TC-011 needs successful A/B/C phases and two verified force-stops');
      }
    }
  }
  return value;
}

export function buildCaseResults(domainPassed, domainLog, deviceEvidence) {
  return TEST_CASES.map((item) => {
    const deviceCase = deviceEvidence?.cases.find((entry) => entry.id === item.id);
    return { ...item, ownerName: '', githubAccount: '',
      hostStatus: domainPassed ? 'PASSED' : 'NOT_PASSED',
      hostScope: '纯领域、故障注入及组件契约；不代替真实设备验收',
      hostEvidence: [domainLog],
      deviceStatus: deviceCase?.status || 'NOT_RUN',
      deviceEvidence: deviceCase?.evidence || [],
      status: deviceCase?.status === 'PASSED' && domainPassed ? 'PASSED'
        : deviceCase?.status === 'FAILED' ? 'FAILED' : 'INCOMPLETE' };
  });
}

export function reportMarkdown(report) {
  const cell = (value) => String(value ?? '').replaceAll('|', '\\|').replaceAll('\n', ' ');
  return `# M-07 自动验证报告\n\n` +
    `- 执行标识：${report.runTag}\n- 开始：${report.startedAt}\n- 完成：${report.finishedAt}\n` +
    `- Git：${report.gitCommit || '未知'}\n- 结论：${report.status}\n` +
    `- 工程：${report.project.bundleName} / ${report.project.ability} / ${report.project.versionName}\n` +
    `- SDK：${report.project.products.map((item) => item.targetSdkVersion).join(', ')}\n` +
    `- Node：${report.environment.node}\n- 设备：${report.device ? JSON.stringify(report.device) : '未执行设备验收'}\n\n` +
    `| 检查 | 状态 | 日志 |\n| --- | --- | --- |\n` +
    report.checks.map((check) => `| ${cell(check.id)} | ${check.status} | ${cell(check.log || check.reason)} |`).join('\n') +
    `\n\n领域与组件契约：${report.domainTests.passed} 项通过，${report.domainTests.failed} 项失败。\n\n` +
    `| 用例 | 负责人 | 内容 | 宿主逻辑 | 设备验收 | 综合 |\n| --- | --- | --- | --- | --- | --- |\n` +
    report.cases.map((entry) => `| ${entry.id} | ${entry.owner}（姓名/账号待填写） | ${entry.title} | ${entry.hostStatus} | ${entry.deviceStatus} | ${entry.status} |`).join('\n') +
    `\n\n宿主测试通过不能记为设备 UI 或真实进程恢复通过。未执行、跳过和超时均保留各自状态。\n` +
    `\n性能与屏幕录制：${report.device ? '以设备证据文件及其测量方法为准。' : '尚未提供设备证据。'}\n`;
}

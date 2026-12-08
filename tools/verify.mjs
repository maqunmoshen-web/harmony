#!/usr/bin/env node
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DEVECO, DEFAULT_HDC, buildCaseResults, commandSucceeded, parseSuiteCounts,
  projectMetadata, reportMarkdown, runCommand, runTag, validateDeviceEvidence, writeJson } from './test-support.mjs';
import { writeFileSync } from 'node:fs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function parseVerifyArgs(argv) {
  const options = { build: true, strict: false };
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--no-build') options.build = false;
    else if (flag === '--strict') options.strict = true;
    else if (['--output', '--device-evidence'].includes(flag)) {
      if (!argv[i + 1] || argv[i + 1].startsWith('--')) throw new Error(`Missing value: ${flag}`);
      options[flag === '--output' ? 'output' : 'deviceEvidence'] = argv[++i];
    } else if (flag === '--help') options.help = true;
    else throw new Error(`Unknown option: ${flag}`);
  }
  return options;
}

export async function verify(options, execute = runCommand) {
  const tag = runTag();
  const directory = path.resolve(root, options.output || path.join('artifacts', 'verification', tag));
  const relative = (file) => path.relative(root, file).replaceAll('\\', '/');
  const report = {
    schemaVersion: 1, runTag: tag, startedAt: new Date().toISOString(),
    project: projectMetadata(root), environment: { node: process.version, platform: process.platform,
      architecture: process.arch, devecoPath: DEVECO },
    checks: [], domainTests: { suites: [], passed: 0, failed: 0 },
  };
  const git = await execute('git', ['rev-parse', 'HEAD'], { cwd: root });
  report.gitCommit = commandSucceeded(git) ? git.stdout.trim() : '';
  const gitStatus = await execute('git', ['status', '--porcelain'], { cwd: root });
  report.sourceDirty = !commandSucceeded(gitStatus) || gitStatus.stdout.trim().length > 0;
  const pluginPackage = path.join(DEVECO, 'tools', 'hvigor', 'hvigor-ohos-plugin', 'package.json');
  if (existsSync(pluginPackage)) report.environment.hvigorOhosPlugin = JSON.parse(readFileSync(pluginPackage, 'utf8')).version;
  const hdc = process.env.HDC_PATH || DEFAULT_HDC;
  if (existsSync(hdc)) {
    const version = await execute(hdc, ['version'], { cwd: root });
    report.environment.hdc = version.stdout.trim();
  }
  const commands = [
    ['requirements-docs', 'pwsh', ['-NoProfile', '-File', 'tests/Validate-Requirements.ps1']],
    ['technical-docs', 'pwsh', ['-NoProfile', '-File', 'tests/Validate-TechnicalDocs.ps1']],
    ['design-docs', 'pwsh', ['-NoProfile', '-File', 'tests/Validate-DesignDocs.ps1']],
    ['domain-tests', process.execPath, ['tests/run-domain-tests.mjs']],
    ['delivery-tool-tests', process.execPath, ['tests/delivery-tools.test.mjs']],
  ];
  if (options.build) commands.push(['sdk-build', process.execPath, ['tools/deveco-mcp.mjs', 'build']]);
  for (const [id, executable, args] of commands) {
    process.stdout.write(`\n[verify] ${id}\n`);
    const log = path.join(directory, `${id}.log`);
    const result = await execute(executable, args, { cwd: root, log, stream: true, timeoutMs: 900000 });
    const successful = commandSucceeded(result) &&
      (id !== 'sdk-build' || result.stdout.includes('BUILD SUCCESSFUL'));
    report.checks.push({ id, status: result.timedOut ? 'TIMEOUT' : successful ? 'PASSED' : 'FAILED',
      command: [executable, ...args], exitCode: result.exitCode, durationMs: result.durationMs, log: relative(log) });
    if (id === 'domain-tests') report.domainTests = parseSuiteCounts(result.stdout);
  }
  if (!options.build) report.checks.push({ id: 'sdk-build', status: 'SKIPPED', reason: '--no-build explicitly supplied' });
  const domain = report.checks.find((check) => check.id === 'domain-tests');
  let deviceEvidence;
  if (options.deviceEvidence) {
    const filename = path.resolve(root, options.deviceEvidence);
    deviceEvidence = validateDeviceEvidence(JSON.parse(readFileSync(filename, 'utf8')), root);
    report.device = deviceEvidence.device;
    report.deviceEvidenceFile = relative(filename);
  }
  report.cases = buildCaseResults(domain.status === 'PASSED' && report.domainTests.failed === 0 &&
    report.domainTests.passed > 0, domain.log, deviceEvidence);
  const hostFailed = report.checks.some((check) => ['FAILED', 'TIMEOUT'].includes(check.status));
  const hostComplete = report.checks.every((check) => check.status === 'PASSED');
  const deviceComplete = report.cases.every((entry) => entry.status === 'PASSED');
  report.status = hostFailed ? 'FAILED' : hostComplete && deviceComplete ? 'PASSED' : 'INCOMPLETE';
  report.hostStatus = hostFailed ? 'FAILED' : hostComplete ? 'PASSED' : 'INCOMPLETE';
  report.finishedAt = new Date().toISOString();
  writeJson(path.join(directory, 'report.json'), report);
  writeFileSync(path.join(directory, 'report.md'), reportMarkdown(report), 'utf8');
  process.stdout.write(`\n[verify] ${report.status}; host=${report.hostStatus}\n${directory}\n`);
  return { report, directory, exitCode: hostFailed ? 1 : options.strict && report.status !== 'PASSED' ? 2 : 0 };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseVerifyArgs(process.argv.slice(2));
    if (options.help) console.log('node tools/verify.mjs [--output <directory>] [--no-build] [--device-evidence <json>] [--strict]\n' +
      'Default: validate docs, domain rules, delivery tools and SDK build; write JSON + Markdown.\n' +
      '--strict exits 2 until every device acceptance case is evidenced; skipped checks never count as passed.');
    else process.exitCode = (await verify(options)).exitCode;
  } catch (error) { console.error(error.stack); process.exitCode = 1; }
}

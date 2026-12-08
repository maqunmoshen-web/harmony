#!/usr/bin/env node
import path from 'node:path';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { TEST_CASES, validateDeviceEvidence, writeJson } from './test-support.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function mergeDeviceEvidence(ordinary, restart, projectRoot = root) {
  validateDeviceEvidence(ordinary, projectRoot);
  validateDeviceEvidence(restart, projectRoot);
  if (ordinary.device.id !== restart.device.id) throw new Error('Cannot merge evidence from different devices');
  const cases = new Map(ordinary.cases.map((entry) => [entry.id, entry]));
  for (const next of restart.cases) {
    const previous = cases.get(next.id);
    if (!previous || (previous.status === 'NOT_RUN' && next.status === 'PASSED')) cases.set(next.id, next);
    else if (next.status === 'NOT_RUN' && previous.status === 'PASSED') continue;
    else if (JSON.stringify(previous) !== JSON.stringify(next)) throw new Error(`Conflicting device evidence for ${next.id}: ${previous.status} / ${next.status}`);
  }
  const ordered = TEST_CASES.map((item) => cases.get(item.id) || { id: item.id, status: 'NOT_RUN', evidence: [] });
  const merged = { schemaVersion: 1, generatedAt: new Date().toISOString(),
    device: { ...ordinary.device, ...restart.device },
    status: ordered.every((entry) => entry.status === 'PASSED') ? 'PASSED' : 'INCOMPLETE',
    cases: ordered,
    performance: [...(ordinary.performance || []), ...(restart.performance || [])],
    performanceScope: ordinary.performanceScope || restart.performanceScope ||
      'Refer to each metric scope and timer; no unmeasured latency is inferred.' };
  return validateDeviceEvidence(merged, projectRoot);
}

export function parseMergeArgs(argv) {
  const options = {};
  for (let i = 0; i < argv.length; i++) {
    const flag = argv[i];
    if (flag === '--help') options.help = true;
    else if (['--ordinary', '--restart', '--output'].includes(flag)) {
      const value = argv[++i];
      if (!value || value.startsWith('--')) throw new Error(`Missing value: ${flag}`);
      options[flag.substring(2)] = value;
    } else throw new Error(`Unknown option: ${flag}`);
  }
  if (!options.help && (!options.ordinary || !options.restart || !options.output)) {
    throw new Error('--ordinary, --restart and --output are required');
  }
  return options;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const options = parseMergeArgs(process.argv.slice(2));
    if (options.help) console.log('node tools/merge-device-evidence.mjs --ordinary <evidence.json> --restart <device-evidence.json> --output <combined.json>\n' +
      'Requires the same device and valid evidence files. Only a passed result can replace NOT_RUN; conflicting results are rejected.');
    else {
      const ordinary = path.resolve(root, options.ordinary);
      const restart = path.resolve(root, options.restart);
      const merged = mergeDeviceEvidence(JSON.parse(readFileSync(ordinary, 'utf8')), JSON.parse(readFileSync(restart, 'utf8')));
      merged.sourceReports = [ordinary, restart].map((filename) => path.relative(root, filename).replaceAll('\\', '/'));
      const output = path.resolve(root, options.output);
      writeJson(output, merged);
      console.log(`${merged.status}: ${output}`);
    }
  } catch (error) { console.error(error.stack); process.exitCode = 1; }
}

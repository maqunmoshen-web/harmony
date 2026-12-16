#!/usr/bin/env node
/**
 * Domain test runner.
 *
 * The pure ArkTS modules under entry/src/main/ets have no ArkUI or @kit imports,
 * so they can be transpiled with the TypeScript compiler bundled with DevEco
 * Studio and executed on Node. This keeps the business rules under real test
 * without a device. Canvas drawing commands are checked with a recording
 * context; ArkUI source is compiled by the DevEco build. Device visuals and
 * native gestures still require a connected device.
 */
import { createRequire } from 'node:module';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(here, '..');
const sourceRoot = path.join(repoRoot, 'entry', 'src', 'main', 'ets');
const outputRoot = path.join(here, '.tmp-domain');
const deveco = process.env.DEVECO_PATH || 'C:\\Program Files\\Huawei\\DevEco Studio';

const candidates = [
  process.env.DEVECO_TYPESCRIPT,
  path.join(deveco, 'tools', 'hvigor', 'hvigor', 'node_modules', 'typescript'),
  path.join(deveco, 'tools', 'hvigor', 'hvigor-ohos-plugin', 'node_modules', 'typescript'),
].filter(Boolean);

const typescriptPath = candidates.find((candidate) =>
  existsSync(path.join(candidate, 'lib', 'typescript.js')));
if (!typescriptPath) {
  console.error('TypeScript compiler not found. Set DEVECO_TYPESCRIPT to the typescript package directory.');
  process.exit(1);
}

const require = createRequire(import.meta.url);
const ts = require(path.join(typescriptPath, 'lib', 'typescript.js'));

const modules = [
  'model/SpacePlan.ets',
  'model/Errors.ets',
  'model/Validation.ets',
  'catalog/TemplateCatalog.ets',
  'catalog/ItemCatalog.ets',
  'domain/Geometry.ets',
  'domain/LayoutValidator.ets',
  'domain/LayoutAdvisor.ets',
  'domain/HistoryManager.ets',
  'domain/EditorEngine.ets',
  'state/EditorStore.ets',
  'state/AppController.ets',
  'platform/Ids.ets',
  'platform/FrameScheduler.ets',
  'platform/PerformanceProbe.ets',
  'theme/Tokens.ets',
  'render/ItemGlyph.ets',
  'render/SceneRenderer.ets',
  'render/PreviewRenderer.ets',
  'render/InputAdapter.ets',
  'repository/PlanStore.ets',
  'repository/PlanCodec.ets',
  'repository/PlanExporter.ets',
  'repository/PlanRepository.ets',
];

// Keep cleanup inside this repository's fixed scratch directory.
if (path.dirname(outputRoot) !== here) throw new Error('Unsafe test output path');
rmSync(outputRoot, { recursive: true, force: true });
for (const relative of modules) {
  const source = readFileSync(path.join(sourceRoot, relative), 'utf8');
  const result = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      esModuleInterop: true,
    },
    reportDiagnostics: true,
    fileName: relative.replace(/\.ets$/, '.ts'),
  });
  const diagnostics = (result.diagnostics ?? []).filter((d) => d.category === ts.DiagnosticCategory.Error);
  if (diagnostics.length) {
    throw new Error(`${relative}: ${diagnostics.map((d) => ts.flattenDiagnosticMessageText(d.messageText, '\n')).join('\n')}`);
  }
  const output = path.join(outputRoot, relative.replace(/\.ets$/, '.js'));
  mkdirSync(path.dirname(output), { recursive: true });
  writeFileSync(output, result.outputText, 'utf8');
}

process.env.DOMAIN_TMP = outputRoot;
await import(pathToFileURL(path.join(here, 'domain.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'models.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'editor.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'canvas.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'integration.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'geometry.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'layout-advisor.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'plan-export.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'persistence.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'app-controller.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'page-contract.test.mjs')).href);
await import(pathToFileURL(path.join(here, 'performance-probe.test.mjs')).href);

import { hilog } from '@kit.PerformanceAnalysisKit';
import { Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { LayoutValidator } from '../../../main/ets/domain/LayoutValidator';
import { TemplateCatalog } from '../../../main/ets/catalog/TemplateCatalog';
import { PaintSample } from '../../../main/ets/platform/PerformanceProbe';
import { editor } from './Core.test';
import { connectedDriver, launchHome, newSpace, required, tap } from './UiSupport';
import { testParameter } from './TestParameters';

class Timing {
  samples: number;
  p50Ms: number;
  p95Ms: number;
  maxMs: number;
  constructor(values: number[]) {
    const sorted = values.slice().sort((a: number, b: number) => a - b);
    this.samples = sorted.length;
    this.p50Ms = sorted[Math.floor((sorted.length - 1) * 0.5)];
    this.p95Ms = sorted[Math.ceil((sorted.length - 1) * 0.95)];
    this.maxMs = sorted[sorted.length - 1];
  }
}

class PerformanceEvidence {
  runTag: string;
  itemCount: number = 30;
  units: string = 'milliseconds';
  timer: string = 'Date.now (1ms granularity; zero means below timer resolution)';
  scope: string = 'device runtime domain: drag snapshot/conflicts; excludes UITest IPC and display latency';
  coldAddMs: number;
  drag: Timing;
  conflicts: Timing;
  constructor(coldAdd: number, drag: number[], conflicts: number[]) {
    this.runTag = testParameter('runTag') || 'manual';
    this.coldAddMs = coldAdd;
    this.drag = new Timing(drag);
    this.conflicts = new Timing(conflicts);
  }
}

class UiPerformanceEvidence {
  runTag: string;
  scope: string = 'real editor Canvas synchronous submission and Pan callback to submission; excludes GPU presentation';
  timer: string = 'Date.now (1ms granularity)';
  itemCount: number = 30;
  planId: string;
  first30ItemPaintMs: number;
  paintSamples: number;
  panSamples: number;
  draw: Timing;
  inputToDraw: Timing;
  uiTestRoundtrip: Timing;
  constructor(samples: PaintSample[], pans: PaintSample[], roundtrips: number[]) {
    this.runTag = testParameter('runTag') || 'manual';
    this.planId = samples[0].planId;
    this.first30ItemPaintMs = samples[0].drawMs;
    this.paintSamples = samples.length;
    this.panSamples = pans.length;
    this.draw = new Timing(samples.map((sample: PaintSample) => sample.drawMs));
    this.inputToDraw = new Timing(pans.map((sample: PaintSample) => sample.inputToDrawMs));
    this.uiTestRoundtrip = new Timing(roundtrips);
  }
}

export default function performanceTests(): void {
  describe('SpaceStudioPerformance', () => {
    it('NFR003_30_items_domain_drag_and_conflict_timings', 0, () => {
      const engine = editor();
      const coldStart = Date.now();
      for (let item = 0; item < 30; item++) engine.add('chair');
      const coldAdd = Date.now() - coldStart;
      const id = engine.view().selectedItemId;
      const template = TemplateCatalog.find('dorm');
      if (template === undefined) throw new Error('Missing template');
      expect(engine.view().plan.items.length).assertEqual(30);
      expect(engine.conflicts().length).assertEqual(435);
      const dragSamples: number[] = [];
      const conflictSamples: number[] = [];
      engine.beginDrag(id);
      for (let sample = 0; sample < 60; sample++) {
        const start = Date.now();
        engine.updateDrag(sample % 20, sample % 10);
        dragSamples.push(Date.now() - start);
        const plan = engine.currentPlan();
        const geometryStart = Date.now();
        LayoutValidator.check(template, plan.items);
        conflictSamples.push(Date.now() - geometryStart);
      }
      engine.endDrag();
      const evidence = new PerformanceEvidence(coldAdd, dragSamples, conflictSamples);
      hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_PERFORMANCE:%{public}s', JSON.stringify(evidence));
      expect(evidence.drag.maxMs < 100).assertTrue();
      expect(evidence.conflicts.maxMs < 100).assertTrue();
    });

    it('NFR003_real_30_item_canvas_and_pan_submission_timings', 0, async () => {
      const driver = connectedDriver();
      AppStorage.setOrCreate<string>('m07MetricsSession', `ui-${Date.now()}`);
      AppStorage.setOrCreate<string>('m07Metrics', '[]');
      AppStorage.setOrCreate<boolean>('m07MetricsEnabled', true);
      try {
        await launchHome(driver);
        await newSpace(driver, 'dorm');
        for (let count = 0; count < 30; count++) await tap(driver, 'item-type-chair');
        await required(driver, 'conflict-summary');
        const summaryText = await driver.waitForComponent(ON.text('435 对重叠'), 5000);
        expect(summaryText !== undefined && summaryText !== null).assertTrue();
        const bounds = await (await required(driver, 'editor-canvas')).getBounds();
        let x = Math.round((bounds.left + bounds.right) / 2);
        const y = Math.round((bounds.top + bounds.bottom) / 2);
        const roundtrips: number[] = [];
        for (let gesture = 0; gesture < 6; gesture++) {
          const next = x + (gesture % 2 === 0 ? 60 : -60);
          const start = Date.now();
          await driver.swipe(x, y, next, y, 400);
          roundtrips.push(Date.now() - start);
          x = next;
          await driver.delayMs(200);
        }
        const raw = AppStorage.get<string>('m07Metrics');
        if (raw === undefined) throw new Error('Canvas metrics were not published by the real editor');
        const parsed = JSON.parse(raw) as PaintSample[];
        const samples = parsed.filter((sample: PaintSample) => sample.itemCount === 30);
        const pans = samples.filter((sample: PaintSample) => sample.inputToDrawMs >= 0);
        expect(samples.length > 0).assertTrue();
        expect(pans.length > 0).assertTrue();
        if (samples.length === 0 || pans.length === 0) {
          throw new Error('Actual 30-item paints and Pan-to-draw samples are both required');
        }
        const evidence = new UiPerformanceEvidence(samples, pans, roundtrips);
        hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_UI_PERFORMANCE:%{public}s', JSON.stringify(evidence));
        expect(evidence.draw.maxMs < 100).assertTrue();
        expect(evidence.inputToDraw.maxMs < 100).assertTrue();
      } finally {
        AppStorage.setOrCreate<boolean>('m07MetricsEnabled', false);
        await launchHome(driver);
      }
    });
  });
}

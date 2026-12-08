/** Opt-in measurements for device acceptance; never stores or changes layouts. */
export class PaintSample {
  planId: string;
  itemCount: number;
  revision: number;
  drawMs: number;
  inputToDrawMs: number;
  recordedAt: number;

  constructor(planId: string, itemCount: number, revision: number, start: number, inputStart: number, end: number) {
    this.planId = planId;
    this.itemCount = itemCount;
    this.revision = revision;
    this.drawMs = end - start;
    this.inputToDrawMs = inputStart < 0 ? -1 : end - inputStart;
    this.recordedAt = end;
  }
}

export class PerformanceProbe {
  private static session: string = '';
  private static samples: PaintSample[] = [];

  static enabled(): boolean {
    return AppStorage.get<boolean>('m07MetricsEnabled') === true;
  }

  static start(): number {
    return PerformanceProbe.enabled() ? Date.now() : -1;
  }

  static record(planId: string, itemCount: number, revision: number, start: number, inputStart: number): void {
    if (start < 0 || !PerformanceProbe.enabled()) {
      return;
    }
    // Stop the timer before serializing diagnostics. This measures synchronous
    // Canvas submission, not GPU presentation or the UITest transport roundtrip.
    const end = Date.now();
    const session = AppStorage.get<string>('m07MetricsSession') ?? '';
    if (session !== PerformanceProbe.session) {
      PerformanceProbe.samples = [];
      PerformanceProbe.session = session;
    }
    PerformanceProbe.samples.push(new PaintSample(planId, itemCount, revision, start, inputStart, end));
    if (PerformanceProbe.samples.length > 256) {
      PerformanceProbe.samples.shift();
    }
    AppStorage.setOrCreate<string>('m07Metrics', JSON.stringify(PerformanceProbe.samples));
  }
}

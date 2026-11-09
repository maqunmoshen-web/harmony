/** One-shot frame requests. The timer port also lets tests advance a frame
 * without sleeps or a device. No persistent render loop is created. */
export interface FrameTimer {
  schedule(callback: () => void, delayMs: number): number;
  cancel(handle: number): void;
}

export class TimeoutFrameTimer implements FrameTimer {
  schedule(callback: () => void, delayMs: number): number {
    return setTimeout(callback, delayMs);
  }

  cancel(handle: number): void {
    clearTimeout(handle);
  }
}

export class FrameScheduler {
  private timer: FrameTimer;
  private handle: number = -1;
  private latest: (() => void) | undefined = undefined;
  private active: boolean = true;
  private disposed: boolean = false;
  private generation: number = 0;

  constructor(timer: FrameTimer = new TimeoutFrameTimer()) {
    this.timer = timer;
  }

  request(draw: () => void): void {
    if (!this.active || this.disposed) {
      return;
    }
    this.latest = draw;
    if (this.handle >= 0) {
      return;
    }
    const generation = this.generation;
    this.handle = this.timer.schedule(() => {
      // A canceled callback may already have entered the platform queue.
      if (generation !== this.generation) {
        return;
      }
      this.handle = -1;
      const next = this.latest;
      this.latest = undefined;
      if (this.active && !this.disposed && next !== undefined) {
        next();
      }
    }, 16);
  }

  cancel(): void {
    this.generation += 1;
    if (this.handle >= 0) {
      this.timer.cancel(this.handle);
    }
    this.handle = -1;
    this.latest = undefined;
  }

  setActive(active: boolean): void {
    this.active = active;
    if (!active) {
      this.cancel();
    }
  }

  dispose(): void {
    this.disposed = true;
    this.cancel();
  }
}

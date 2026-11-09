export interface Clock {
  now(): string;
}

export interface IdSource {
  next(prefix: string): string;
}

export class SystemClock implements Clock {
  now(): string {
    return new Date().toISOString();
  }
}

export class SystemIdSource implements IdSource {
  private counter: number = 0;

  next(prefix: string): string {
    this.counter += 1;
    const stamp = Date.now().toString(36);
    const random = Math.floor(Math.random() * 1679616).toString(36);
    return `${prefix}-${stamp}${this.counter.toString(36)}${random}`;
  }
}

export class FixedIdSource implements IdSource {
  private counter: number = 0;

  next(prefix: string): string {
    this.counter += 1;
    return `${prefix}-${this.counter}`;
  }
}

export class FixedClock implements Clock {
  private current: string;

  constructor(current: string) {
    this.current = current;
  }

  now(): string {
    return this.current;
  }
}

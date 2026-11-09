export interface Clock {
  now(): string;
}

export interface IdSource {
  next(prefix: string): string;
}

/** One application-scoped source reserves loaded and newly allocated IDs. */
export class UniqueIdSource implements IdSource {
  private source: IdSource;
  private reserved: Set<string> = new Set<string>();

  constructor(source: IdSource) {
    this.source = source;
  }

  reserve(existingIds: string[]): void {
    for (let i = 0; i < existingIds.length; i++) {
      this.reserved.add(existingIds[i]);
    }
  }

  next(prefix: string): string {
    for (let attempt = 0; attempt < 100; attempt++) {
      const candidate = this.source.next(prefix);
      if (!this.reserved.has(candidate)) {
        this.reserved.add(candidate);
        return candidate;
      }
    }
    throw new Error('无法生成唯一 ID');
  }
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

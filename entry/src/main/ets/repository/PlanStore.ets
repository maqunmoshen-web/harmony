/** Storage port used by PlanRepository. Platform code implements it; tests use
 * an in-memory fake. Keeping the port free of @kit imports lets the repository
 * be exercised outside a device. */
export interface PlanStore {
  listNames(): Promise<string[]>;
  readUtf8(name: string): Promise<string>;
  writeNewUtf8AndFlush(name: string, text: string): Promise<void>;
  renameToAbsent(source: string, target: string): Promise<void>;
  removeIfExists(name: string): Promise<void>;
}

/** A platform failure, kept separate from errors in decoded business data. */
export class FileStoreError extends Error {
  operation: string;

  constructor(operation: string) {
    super(`File store operation failed: ${operation}`);
    this.operation = operation;
  }
}

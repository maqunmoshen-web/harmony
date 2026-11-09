/** Storage port used by PlanRepository. Platform code implements it; tests use
 * an in-memory fake. Keeping the port free of @kit imports lets the repository
 * be exercised outside a device. */
export interface PlanStore {
  listNames(): Promise<string[]>;
  exists(name: string): Promise<boolean>;
  read(name: string): Promise<string>;
  write(name: string, text: string): Promise<void>;
}

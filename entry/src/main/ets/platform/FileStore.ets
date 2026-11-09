import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { FileStoreError, PlanStore } from '../repository/PlanStore';

/** Single-process adapter. PlanRepository is the sole serialized writer. */
export class FilePlanStore implements PlanStore {
  private directory: string;

  constructor(filesDir: string) {
    this.directory = `${filesDir}/plans`;
  }

  private ensureDirectory(): void {
    if (!fs.accessSync(this.directory)) {
      fs.mkdirSync(this.directory, true);
    }
  }

  private path(name: string): string {
    if (!/^[A-Za-z0-9_-]{1,64}(?:\.(json|bak)|\.[A-Za-z0-9_-]+\.(tmp|corrupt))$/.test(name)) {
      throw new FileStoreError('invalid-name');
    }
    return `${this.directory}/${name}`;
  }

  async listNames(): Promise<string[]> {
    try {
      this.ensureDirectory();
      // Include backups for recovery. Unknown files are never deleted or
      // treated as independent plans; filtering belongs to the repository.
      return fs.listFileSync(this.directory);
    } catch (error) {
      throw new FileStoreError('list');
    }
  }

  async readUtf8(name: string): Promise<string> {
    try {
      this.ensureDirectory();
      return fs.readTextSync(this.path(name), { encoding: 'utf-8' });
    } catch (error) {
      throw new FileStoreError('read');
    }
  }

  async writeNewUtf8AndFlush(name: string, text: string): Promise<void> {
    let file: fs.File | undefined = undefined;
    try {
      this.ensureDirectory();
      const target = this.path(name);
      // API 17 exposes no EXCL open flag. Check and CREATE execute together
      // synchronously, with no yield; the repository owns all writes in this
      // app process. Never truncate an existing file or rely on overwrite.
      if (fs.accessSync(target)) {
        throw new FileStoreError('already-exists');
      }
      file = fs.openSync(target, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
      const bytes = new util.TextEncoder().encodeInto(text);
      let written = 0;
      while (written < bytes.byteLength) {
        const remaining = bytes.slice(written).buffer;
        // Omit offset so every short write continues at the descriptor's
        // current position, independent of SDK offset interpretation.
        const count = fs.writeSync(file.fd, remaining, { length: remaining.byteLength });
        if (count <= 0 || count > remaining.byteLength) {
          throw new FileStoreError('short-write');
        }
        written += count;
      }
      fs.fsyncSync(file.fd);
    } catch (error) {
      throw new FileStoreError('write-and-flush');
    } finally {
      if (file !== undefined) {
        try {
          fs.closeSync(file);
        } catch (error) {
          throw new FileStoreError('close');
        }
      }
    }
  }

  async renameToAbsent(source: string, target: string): Promise<void> {
    try {
      this.ensureDirectory();
      const destination = this.path(target);
      if (fs.accessSync(destination)) {
        throw new FileStoreError('already-exists');
      }
      fs.renameSync(this.path(source), destination);
    } catch (error) {
      throw new FileStoreError('rename');
    }
  }

  async removeIfExists(name: string): Promise<void> {
    try {
      this.ensureDirectory();
      const target = this.path(name);
      if (fs.accessSync(target)) {
        fs.unlinkSync(target);
      }
    } catch (error) {
      throw new FileStoreError('remove');
    }
  }
}

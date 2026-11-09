import { fileIo as fs } from '@kit.CoreFileKit';
import { PlanStore } from '../repository/PlanStore';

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

  async listNames(): Promise<string[]> {
    this.ensureDirectory();
    const names = fs.listFileSync(this.directory);
    const plans: string[] = [];
    for (let i = 0; i < names.length; i++) {
      if (names[i].endsWith('.json') && !names[i].startsWith('.')) {
        plans.push(names[i]);
      }
    }
    return plans;
  }

  async exists(name: string): Promise<boolean> {
    this.ensureDirectory();
    return fs.accessSync(`${this.directory}/${name}`);
  }

  async read(name: string): Promise<string> {
    this.ensureDirectory();
    return fs.readTextSync(`${this.directory}/${name}`);
  }

  async write(name: string, text: string): Promise<void> {
    this.ensureDirectory();
    const target = `${this.directory}/${name}`;
    const temporary = `${this.directory}/.tmp-${name}`;
    const backup = `${this.directory}/.bak-${name}`;
    try {
      const file = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
      fs.closeSync(file);
      if (fs.accessSync(backup)) {
        fs.unlinkSync(backup);
      }
      if (fs.accessSync(target)) {
        fs.renameSync(target, backup);
      }
      fs.renameSync(temporary, target);
      if (fs.accessSync(backup)) {
        fs.unlinkSync(backup);
      }
    } catch (error) {
      if (!fs.accessSync(target) && fs.accessSync(backup)) {
        fs.renameSync(backup, target);
      }
      if (fs.accessSync(temporary)) {
        fs.unlinkSync(temporary);
      }
      throw new Error('WRITE_FAILED');
    }
  }
}

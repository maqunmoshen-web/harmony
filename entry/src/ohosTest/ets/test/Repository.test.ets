import { abilityDelegatorRegistry } from '@kit.TestKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { describe, expect, it } from '@ohos/hypium';
import { FilePlanStore } from '../../../main/ets/platform/FileStore';
import { FixedClock } from '../../../main/ets/platform/Ids';
import { PlanRepository } from '../../../main/ets/repository/PlanRepository';
import { PlanCodec } from '../../../main/ets/repository/PlanCodec';
import { PlanStore } from '../../../main/ets/repository/PlanStore';
import { SpacePlan } from '../../../main/ets/model/SpacePlan';
import { editor, TEST_TIME } from './Core.test';

export function fixture(id: string, name: string = '设备往返'): SpacePlan {
  const engine = editor();
  engine.add('bed');
  const item = engine.view().selectedItemId;
  engine.move(item, 150, 180);
  engine.transform(item, 1.2, 90);
  const result = engine.prepareSave(name);
  if (result.value === undefined) throw new Error('Missing fixture');
  result.value.id = id;
  return result.value;
}

/** Test-owned root, deliberately outside the normal filesDir/plans folder. */
async function sandbox(run: (store: FilePlanStore) => Promise<void>): Promise<void> {
  const filesDir = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().filesDir;
  const root = `${filesDir}/m07-${Date.now()}-${Math.floor(Math.random() * 1000000)}`;
  const store = new FilePlanStore(root);
  try {
    await run(store);
  } finally {
    const owned = `${root}/plans`;
    if (!root.startsWith(`${filesDir}/m07-`) || root.indexOf('..') >= 0) {
      throw new Error('Unsafe test cleanup root');
    }
    if (fs.accessSync(owned)) {
      const names = fs.listFileSync(owned);
      for (let index = 0; index < names.length; index++) {
        // The fresh directory belongs only to this test; never touch app plans.
        if (names[index].indexOf('/') >= 0 || names[index].indexOf('..') >= 0) {
          throw new Error('Unsafe test cleanup name');
        }
        fs.unlinkSync(`${owned}/${names[index]}`);
      }
      fs.rmdirSync(owned);
    }
    if (fs.accessSync(root)) fs.rmdirSync(root);
  }
}

class MemoryFiles implements PlanStore {
  files: Map<string, string> = new Map<string, string>();
  renames: number = 0;
  failRename: number = -1;

  async listNames(): Promise<string[]> { return Array.from(this.files.keys()); }
  async readUtf8(name: string): Promise<string> {
    const text = this.files.get(name);
    if (text === undefined) throw new Error('missing');
    return text;
  }
  async writeNewUtf8AndFlush(name: string, text: string): Promise<void> {
    if (this.files.has(name)) throw new Error('exists');
    this.files.set(name, text);
  }
  async renameToAbsent(source: string, target: string): Promise<void> {
    this.renames += 1;
    const value = this.files.get(source);
    if (this.renames === this.failRename || value === undefined || this.files.has(target)) {
      throw new Error('rename failure');
    }
    this.files.set(target, value);
    this.files.delete(source);
  }
  async removeIfExists(name: string): Promise<void> { this.files.delete(name); }
}

export default function repositoryTests(): void {
  describe('SpaceStudioRepository', () => {
    it('TC006_real_sandbox_three_same_name_roundtrips_and_updates', 0, async () => {
      await sandbox(async (files: FilePlanStore) => {
        const repository = new PlanRepository(files, new FixedClock(TEST_TIME));
        const originals: SpacePlan[] = [];
        for (let index = 0; index < 3; index++) {
          const original = fixture(`roundtrip-${index}`, '同名😀方案');
          originals.push(original);
          expect((await repository.save(original)).ok).assertTrue();
        }
        const restarted = new PlanRepository(files, new FixedClock(TEST_TIME));
        expect((await restarted.list()).value?.plans.length).assertEqual(3);
        for (let index = 0; index < originals.length; index++) {
          const loaded = await restarted.load(originals[index].id);
          expect(PlanCodec.encode(loaded.value as SpacePlan).value)
            .assertEqual(PlanCodec.encode(originals[index]).value);
        }
        originals[0].items[0].rotation = 180;
        expect((await restarted.save(originals[0])).ok).assertTrue();
        expect((await restarted.list()).value?.plans.length).assertEqual(3);
        expect((await restarted.load(originals[1].id)).value?.items[0].rotation).assertEqual(90);
      });
    });

    it('TC007_real_sandbox_recovers_backup_and_preserves_corrupt_main', 0, async () => {
      await sandbox(async (files: FilePlanStore) => {
        const original = fixture('recovery');
        const repository = new PlanRepository(files, new FixedClock(TEST_TIME));
        expect((await repository.save(original)).ok).assertTrue();
        await files.renameToAbsent('recovery.json', 'recovery.bak');
        await files.writeNewUtf8AndFlush('recovery.interrupted.tmp', '{');
        const restarted = new PlanRepository(files, new FixedClock(TEST_TIME));
        expect((await restarted.load('recovery')).value?.items[0].rotation).assertEqual(90);
        await files.renameToAbsent('recovery.json', 'recovery.bak');
        await files.writeNewUtf8AndFlush('recovery.json', '{broken');
        const listed = await new PlanRepository(files, new FixedClock(TEST_TIME)).list();
        expect(listed.value?.plans.length).assertEqual(1);
        expect(listed.value?.warnings[0].code).assertEqual('RECOVERED_BACKUP');
        const names = await files.listNames();
        expect(names.filter((name: string) => name.endsWith('.corrupt')).length).assertEqual(1);
        expect(await files.readUtf8(names.filter((name: string) => name.endsWith('.corrupt'))[0]))
          .assertEqual('{broken');
      });
    });

    it('TC007_failed_commit_rolls_back_and_queue_accepts_retry', 0, async () => {
      for (let failedStep = 1; failedStep <= 2; failedStep++) {
        const files = new MemoryFiles();
        const repository = new PlanRepository(files, new FixedClock(TEST_TIME));
        const original = fixture('rollback', '旧版本');
        expect((await repository.save(original)).ok).assertTrue();
        files.renames = 0;
        files.failRename = failedStep;
        const update = original.clone();
        update.name = '未提交版本';
        update.items[0].rotation = 180;
        expect((await repository.save(update)).ok).assertFalse();
        expect((await repository.load('rollback')).value?.name).assertEqual('旧版本');
        files.failRename = -1;
        expect((await repository.save(update)).ok).assertTrue();
        expect((await repository.load('rollback')).value?.items[0].rotation).assertEqual(180);
      }
    });

    it('TC008_real_sandbox_isolates_corruption_and_protects_future_versions', 0, async () => {
      await sandbox(async (files: FilePlanStore) => {
        const original = fixture('valid');
        const repository = new PlanRepository(files, new FixedClock(TEST_TIME));
        expect((await repository.save(original)).ok).assertTrue();
        await files.writeNewUtf8AndFlush('broken.json', '{');
        const future = fixture('future');
        const encoded = PlanCodec.encode(future).value;
        if (encoded === undefined) throw new Error('Fixture encoding failed');
        const futureText = encoded.replace('"schemaVersion":1', '"schemaVersion":9');
        await files.writeNewUtf8AndFlush('future.json', futureText);
        const listed = await repository.list();
        expect(listed.value?.plans.length).assertEqual(1);
        expect(listed.value?.warnings.length).assertEqual(2);
        expect((await repository.save(future)).error?.code).assertEqual('UNSUPPORTED_VERSION');
        expect(await files.readUtf8('future.json')).assertEqual(futureText);
        expect((await repository.load('valid')).ok).assertTrue();
      });
    });
  });
}

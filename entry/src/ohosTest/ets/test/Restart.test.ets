import { abilityDelegatorRegistry, Driver } from '@kit.TestKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { describe, expect, it } from '@ohos/hypium';
import { PlanCodec } from '../../../main/ets/repository/PlanCodec';
import { SpacePlan } from '../../../main/ets/model/SpacePlan';
import { Validation } from '../../../main/ets/model/Validation';
import { testParameter } from './TestParameters';
import { connectedDriver, launchHome, liveRepository, newSpace, openById, required, savedByName,
  saveThroughUi, selectCanvasCenter, tap } from './UiSupport';

class RestartManifest {
  runTag: string;
  encodedPlans: string[];
  constructor(runTag: string, encodedPlans: string[]) {
    this.runTag = runTag;
    this.encodedPlans = encodedPlans;
  }
}

class FixtureEvidence {
  runTag: string;
  plans: SpacePlan[];
  constructor(runTag: string, plans: SpacePlan[]) {
    this.runTag = runTag;
    this.plans = plans;
  }
}

function runTag(): string {
  const value = testParameter('runTag');
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{1,28}$/.test(value)) {
    throw new Error('Restart tests require a safe unique host runTag of 1-28 ASCII characters');
  }
  return value;
}

function manifestPath(tag: string): string {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  return `${context.filesDir}/m07-restart-${tag}.json`;
}

function encoded(plan: SpacePlan): string {
  const value = PlanCodec.encode(plan);
  if (!value.ok || value.value === undefined) throw new Error('Invalid persisted restart fixture');
  return value.value;
}

function writeManifest(tag: string, plans: SpacePlan[]): void {
  const manifest = new RestartManifest(tag, plans.map((plan: SpacePlan) => encoded(plan)));
  const file = fs.openSync(manifestPath(tag), fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    const text = JSON.stringify(manifest);
    const bytes = new util.TextEncoder().encodeInto(text);
    let written = 0;
    while (written < bytes.byteLength) {
      const remaining = bytes.slice(written).buffer;
      const count = fs.writeSync(file.fd, remaining, { length: remaining.byteLength });
      if (count <= 0 || count > remaining.byteLength) throw new Error('Failed to write the independent test manifest');
      written += count;
    }
    fs.fsyncSync(file.fd);
  } finally {
    fs.closeSync(file);
  }
}

function readManifest(tag: string): SpacePlan[] {
  const parsed = JSON.parse(fs.readTextSync(manifestPath(tag))) as RestartManifest;
  if (parsed.runTag !== tag || !Array.isArray(parsed.encodedPlans) || parsed.encodedPlans.length !== 3) {
    throw new Error('Missing or mismatched phase A manifest; a new in-memory fixture is not recovery');
  }
  return parsed.encodedPlans.map((text: string) => {
    const decoded = PlanCodec.decode(text);
    if (!decoded.ok || decoded.value === undefined) throw new Error('Invalid phase manifest');
    return decoded.value;
  });
}

function verifyFixture(plan: SpacePlan, index: number, updated: boolean): void {
  const types: string[][] = [['bed'], ['desk', 'chair', 'cabinet'], ['display', 'plant']];
  const widths: number[][] = [[120], [120, 50, 90], [100, 50]];
  const heights: number[][] = [[200], [60, 50, 50], [45, 50]];
  expect(plan.schemaVersion).assertEqual(1);
  expect(Validation.isValidPlanId(plan.id)).assertTrue();
  expect(plan.templateId).assertEqual(index === 1 ? 'booth' : 'dorm');
  expect(plan.items.length).assertEqual(types[index].length);
  expect(Validation.isValidIsoTime(plan.createdAt)).assertTrue();
  expect(Validation.isValidIsoTime(plan.updatedAt)).assertTrue();
  expect(Date.parse(plan.updatedAt) >= Date.parse(plan.createdAt)).assertTrue();
  const ids: string[] = [];
  for (let item = 0; item < types[index].length; item++) {
    const actual = plan.items[item];
    expect(actual.typeId).assertEqual(types[index][item]);
    expect(actual.baseWidth).assertEqual(widths[index][item]);
    expect(actual.baseHeight).assertEqual(heights[index][item]);
    expect(actual.x).assertEqual(index === 1 ? 200 : 300);
    expect(actual.y).assertEqual(index === 1 ? 150 : 200);
    expect(actual.scale).assertEqual(index === 0 ? (updated ? 1.2 : 1.1) : 1);
    expect(actual.rotation).assertEqual(index === 0 ? (updated ? 180 : 90) : 0);
    expect(ids.indexOf(actual.id)).assertEqual(-1);
    ids.push(actual.id);
  }
}

async function verifyPersisted(plans: SpacePlan[], updated: boolean): Promise<void> {
  for (let index = 0; index < plans.length; index++) {
    const actual = await liveRepository().load(plans[index].id);
    expect(actual.ok).assertTrue();
    if (actual.value === undefined) throw new Error('A saved plan disappeared after process restart');
    // Canonical full records compare IDs, timestamps, ordering and every field.
    expect(encoded(actual.value)).assertEqual(encoded(plans[index]));
    verifyFixture(actual.value, index, updated);
  }
}

function phasePassed(phase: string, tag: string): void {
  hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_RESTART_PHASE_PASS:%{public}s:%{public}s', phase, tag);
}

/** Each phase is registered only by an explicit host argument in a new aa test. */
export default function restartTests(phase: string): void {
  describe('SpaceStudioRestart', () => {
    if (phase === 'A') {
      it('phaseA_create', 0, async () => {
        const tag = runTag();
        const driver = connectedDriver();
        const types: string[][] = [['bed'], ['desk', 'chair', 'cabinet'], ['display', 'plant']];
        const plans: SpacePlan[] = [];
        await launchHome(driver);
        for (let index = 0; index < 3; index++) {
          await newSpace(driver, index === 1 ? 'booth' : 'dorm');
          for (let item = 0; item < types[index].length; item++) await tap(driver, `item-type-${types[index][item]}`);
          if (index === 0) {
            await tap(driver, 'action-scale-up');
            await tap(driver, 'action-rotate');
          }
          const name = `${tag}-${index}`;
          await saveThroughUi(driver, name);
          const plan = await savedByName(name);
          verifyFixture(plan, index, false);
          plans.push(plan);
          await driver.pressBack();
          await required(driver, 'new-space');
        }
        writeManifest(tag, plans);
        hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_RESTART_FIXTURE:%{public}s',
          JSON.stringify(new FixtureEvidence(tag, plans)));
        phasePassed('A', tag);
      });
    } else if (phase === 'B') {
      it('phaseB_verify_update', 0, async () => {
        const tag = runTag();
        const plans = readManifest(tag);
        const driver = connectedDriver();
        await launchHome(driver);
        await verifyPersisted(plans, false);
        for (let index = 0; index < plans.length; index++) {
          await openById(driver, plans[index].id);
          await selectCanvasCenter(driver);
          const expectedType = index === 0 ? '床' : index === 1 ? '柜' : '绿植';
          expect(await (await required(driver, 'selected-item-properties')).getText()).assertContain(expectedType);
          if (index === 0) {
            await tap(driver, 'action-scale-up');
            await tap(driver, 'action-rotate');
            await saveThroughUi(driver, plans[index].name);
            const updated = await savedByName(plans[index].name);
            verifyFixture(updated, index, true);
            expect(updated.id).assertEqual(plans[index].id);
            expect(updated.createdAt).assertEqual(plans[index].createdAt);
            plans[index] = updated;
          }
          await driver.pressBack();
          await required(driver, 'new-space');
        }
        await verifyPersisted(plans, true);
        writeManifest(tag, plans);
        phasePassed('B', tag);
      });
    } else if (phase === 'C') {
      it('phaseC_verify', 0, async () => {
        const tag = runTag();
        const plans = readManifest(tag);
        const driver = connectedDriver();
        await launchHome(driver);
        await verifyPersisted(plans, true);
        for (let index = 0; index < plans.length; index++) {
          await openById(driver, plans[index].id);
          await selectCanvasCenter(driver);
          if (index === 0) {
            const text = await (await required(driver, 'selected-item-properties')).getText();
            expect(text).assertContain('120%');
            expect(text).assertContain('180°');
          }
          await driver.pressBack();
          await required(driver, 'new-space');
        }
        phasePassed('C', tag);
      });
    }
  });
}

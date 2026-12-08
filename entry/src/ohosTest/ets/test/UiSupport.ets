import { abilityDelegatorRegistry, Component, Driver, ON } from '@kit.TestKit';
import { expect } from '@ohos/hypium';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FilePlanStore } from '../../../main/ets/platform/FileStore';
import { PlanRepository } from '../../../main/ets/repository/PlanRepository';
import { SystemClock } from '../../../main/ets/platform/Ids';
import { PlanSummary, SpacePlan } from '../../../main/ets/model/SpacePlan';
import { testParameter } from './TestParameters';

class UiDiagnostic {
  runTag: string;
  componentId: string;
  screenshot: string;
  captured: boolean;
  constructor(id: string, screenshot: string, captured: boolean) {
    this.runTag = testParameter('runTag') || 'manual';
    this.componentId = id;
    this.screenshot = screenshot;
    this.captured = captured;
  }
}

async function recordUiFailure(driver: Driver, id: string): Promise<void> {
  const tag = (testParameter('runTag') || 'manual').replace(/[^A-Za-z0-9_-]/g, '_').substring(0, 28);
  const target = id.replace(/[^A-Za-z0-9_-]/g, '_').substring(0, 48);
  const path = `/data/local/tmp/m07-${tag}-${Date.now()}-${target}.png`;
  try {
    const captured = await driver.screenCap(path);
    hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_UI_DIAGNOSTIC:%{public}s',
      JSON.stringify(new UiDiagnostic(id, path, captured)));
  } catch (error) {
    // Diagnostics must not replace the original missing-component failure.
    hilog.warn(0x0000, 'STUDIO_TEST', 'STUDIO_UI_DIAGNOSTIC_FAILED:%{public}s', id);
  }
}

export function connectedDriver(): Driver {
  const driver = Driver.create();
  if (driver === undefined || driver === null) {
    throw new Error('UITest Driver initialization failed: start the uitest daemon before aa test; inspect STUDIO_UITEST_DAEMON_START and UiTestKit_Client logs');
  }
  return driver;
}

export function liveFiles(): FilePlanStore {
  const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().createModuleContext('entry');
  return new FilePlanStore(context.filesDir);
}

export function liveRepository(): PlanRepository {
  return new PlanRepository(liveFiles(), new SystemClock());
}

export async function required(driver: Driver, id: string): Promise<Component> {
  if (id.startsWith('item-type-')) {
    const palette = await driver.findComponent(ON.type('Scroll'));
    if (palette !== undefined && palette !== null) {
      const item = await palette.scrollSearch(ON.id(id));
      if (item !== undefined && item !== null) return item;
    }
  }
  try {
    const component = await driver.waitForComponent(ON.id(id), 10000);
    if (component === undefined || component === null) throw new Error(`Missing component: ${id}`);
    return component;
  } catch (error) {
    await recordUiFailure(driver, id);
    throw new Error(error instanceof Error ? error.message : `Unable to find component: ${id}`);
  }
}

export async function tap(driver: Driver, id: string): Promise<void> {
  const component = await required(driver, id);
  expect(await component.isEnabled()).assertTrue();
  await component.click();
  await driver.delayMs(300);
}

export async function launchHome(driver: Driver): Promise<void> {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  const bundle = abilityDelegatorRegistry.getArguments().bundleName;
  await delegator.startAbility({ bundleName: bundle, moduleName: 'entry', abilityName: 'EntryAbility' });
  await driver.delayMs(600);
  for (let count = 0; count < 6; count++) {
    const home = await driver.findComponent(ON.id('new-space'));
    if (home !== undefined && home !== null) return;
    const discard = await driver.findComponent(ON.id('leave-discard'));
    if (discard !== undefined && discard !== null) {
      await discard.click();
    } else {
      await driver.pressBack();
    }
    await driver.delayMs(350);
  }
  await required(driver, 'new-space');
}

export async function newSpace(driver: Driver, template: string): Promise<void> {
  await tap(driver, 'new-space');
  await tap(driver, `template-${template}`);
  await tap(driver, 'template-create');
  await required(driver, 'editor-canvas');
}

export async function saveThroughUi(driver: Driver, name: string): Promise<void> {
  await tap(driver, 'action-save');
  await setSaveName(driver, name);
  await tap(driver, 'save-confirm');
  const result = await required(driver, 'save-result');
  expect(await result.getText()).assertEqual('已保存');
  await driver.delayMs(200);
}

export async function setSaveName(driver: Driver, name: string): Promise<void> {
  await (await required(driver, 'plan-name-input')).inputText(name);
  await driver.delayMs(200);
  // The system IME can cover the bottom confirmation row. Press Back only
  // when that row is not visible; then verify the naming dialog stayed open.
  // If the platform routes Back to the app instead, fail explicitly rather
  // than silently reopening a canceled dialog and pretending input survived.
  const confirm = await driver.findComponent(ON.id('save-confirm'));
  if (confirm === undefined || confirm === null) {
    await driver.pressBack();
    await driver.delayMs(250);
    const retained = await driver.findComponent(ON.id('plan-name-input'));
    if (retained === undefined || retained === null) {
      await recordUiFailure(driver, 'name-dialog-closed-while-hiding-ime');
      throw new Error('Hiding the IME unexpectedly closed the save dialog');
    }
    expect(await retained.getText()).assertEqual(name);
    hilog.info(0x0000, 'STUDIO_TEST', 'STUDIO_UI_KEYBOARD_BACK:name-input-retained');
  }
}

export async function savedByName(name: string): Promise<SpacePlan> {
  const result = await liveRepository().list();
  expect(result.ok).assertTrue();
  if (result.value === undefined) throw new Error('Unable to list actual application files');
  const matches = result.value.plans.filter((summary: PlanSummary) => summary.plan.name === name);
  expect(matches.length).assertEqual(1);
  if (matches.length !== 1) throw new Error(`Expected one saved fixture: ${name}`);
  return matches[0].plan.clone();
}

export async function openById(driver: Driver, id: string): Promise<void> {
  const scroll = await driver.findComponent(ON.type('Scroll'));
  let component: Component | undefined = undefined;
  if (scroll !== undefined && scroll !== null) component = await scroll.scrollSearch(ON.id(`plan-card-${id}`));
  if (component === undefined || component === null) component = await driver.findComponent(ON.id(`plan-card-${id}`));
  if (component === undefined || component === null) throw new Error(`Saved plan card not found: ${id}`);
  await component.click();
  await required(driver, 'editor-canvas');
  await driver.delayMs(350);
}

export async function selectCanvasCenter(driver: Driver): Promise<void> {
  const canvas = await required(driver, 'editor-canvas');
  const bounds = await canvas.getBounds();
  await driver.click(Math.round((bounds.left + bounds.right) / 2), Math.round((bounds.top + bounds.bottom) / 2));
  await driver.delayMs(150);
  await required(driver, 'selected-item-properties');
}

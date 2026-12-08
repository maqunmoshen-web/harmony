import { Driver } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { AppController } from '../../../main/ets/state/AppController';
import { EditorStore } from '../../../main/ets/state/EditorStore';
import { FixedClock, FixedIdSource, UniqueIdSource } from '../../../main/ets/platform/Ids';
import { PlanListResult, PlanRepositoryPort } from '../../../main/ets/repository/PlanRepository';
import { OperationResult } from '../../../main/ets/model/Errors';
import { SpacePlan } from '../../../main/ets/model/SpacePlan';
import { TEST_TIME } from './Core.test';
import { connectedDriver, launchHome, liveFiles, newSpace, required, savedByName, saveThroughUi,
  setSaveName, tap } from './UiSupport';

class FailedSaveRepository implements PlanRepositoryPort {
  async list(): Promise<OperationResult<PlanListResult>> {
    return OperationResult.success(new PlanListResult([], []));
  }
  async load(id: string): Promise<OperationResult<SpacePlan>> {
    return OperationResult.failure<SpacePlan>('PLAN_NOT_FOUND', '测试方案不存在');
  }
  async save(plan: SpacePlan): Promise<OperationResult<SpacePlan>> {
    return OperationResult.failure<SpacePlan>('WRITE_FAILED', '测试注入写入失败');
  }
}

export default function flowTests(): void {
  describe('SpaceStudioFlow', () => {
    it('TC009_real_page_drag_transform_delete_history_save', 0, async () => {
      const driver = connectedDriver();
      let ownedId = '';
      try {
        await launchHome(driver);
        await newSpace(driver, 'dorm');
        await tap(driver, 'item-type-chair');
        const canvas = await required(driver, 'editor-canvas');
        const bounds = await canvas.getBounds();
        const x = Math.round((bounds.left + bounds.right) / 2);
        const y = Math.round((bounds.top + bounds.bottom) / 2);
        const before = await (await required(driver, 'selected-item-properties')).getText();
        await driver.swipe(x, y, x + 60, y - 30, 400);
        await driver.delayMs(250);
        const after = await (await required(driver, 'selected-item-properties')).getText();
        expect(before === after).assertFalse();
        await tap(driver, 'action-scale-up');
        await tap(driver, 'action-rotate');
        expect(await (await required(driver, 'selected-item-properties')).getText()).assertContain('110%');
        expect(await (await required(driver, 'selected-item-properties')).getText()).assertContain('90°');
        await tap(driver, 'action-delete');
        await tap(driver, 'action-undo');
        expect(await (await required(driver, 'selected-item-properties')).getText()).assertContain('90°');
        await tap(driver, 'action-redo');
        await tap(driver, 'action-undo');
        const name = `UI-${Date.now()}`;
        await saveThroughUi(driver, name);
        const plan = await savedByName(name);
        ownedId = plan.id;
        expect(plan.items.length).assertEqual(1);
        expect(plan.items[0].typeId).assertEqual('chair');
        expect(plan.items[0].x === 300 && plan.items[0].y === 200).assertFalse();
        expect(plan.items[0].scale).assertEqual(1.1);
        expect(plan.items[0].rotation).assertEqual(90);
        await driver.pressBack();
        await required(driver, 'new-space');
      } finally {
        await launchHome(driver);
        if (ownedId.length > 0) await liveFiles().removeIfExists(`${ownedId}.json`);
      }
    });

    it('TC010_real_name_input_rejects_blank_and_31_codepoints', 0, async () => {
      const driver = connectedDriver();
      let ownedId = '';
      try {
        await launchHome(driver);
        await newSpace(driver, 'booth');
        await tap(driver, 'item-type-display');
        await tap(driver, 'action-save');
        await setSaveName(driver, '   ');
        expect(await (await required(driver, 'save-confirm')).isEnabled()).assertFalse();
        await setSaveName(driver, '😀'.repeat(30));
        expect(await (await required(driver, 'save-confirm')).isEnabled()).assertTrue();
        await setSaveName(driver, '😀'.repeat(31));
        expect(await (await required(driver, 'save-confirm')).isEnabled()).assertFalse();
        const name = `NAME-${Date.now()}`;
        await setSaveName(driver, name);
        await tap(driver, 'save-confirm');
        expect(await (await required(driver, 'save-result')).getText()).assertEqual('已保存');
        const plan = await savedByName(name);
        ownedId = plan.id;
        expect(plan.name).assertEqual(name);
      } finally {
        await launchHome(driver);
        if (ownedId.length > 0) await liveFiles().removeIfExists(`${ownedId}.json`);
      }
    });

    it('TC012_real_leave_continue_discard_and_save', 0, async () => {
      const driver = connectedDriver();
      let ownedId = '';
      try {
        await launchHome(driver);
        await newSpace(driver, 'dorm');
        await tap(driver, 'item-type-bed');
        await driver.pressBack();
        await tap(driver, 'leave-continue');
        expect(await (await required(driver, 'selected-item-properties')).getText()).assertContain('床');
        await driver.pressBack();
        await tap(driver, 'leave-discard');
        await required(driver, 'new-space');
        await newSpace(driver, 'booth');
        await tap(driver, 'item-type-chair');
        await driver.pressBack();
        await tap(driver, 'leave-save');
        const name = `LEAVE-${Date.now()}`;
        await setSaveName(driver, name);
        await tap(driver, 'save-confirm');
        await required(driver, 'new-space');
        const plan = await savedByName(name);
        ownedId = plan.id;
        expect(plan.templateId).assertEqual('booth');
        expect(plan.items[0].typeId).assertEqual('chair');
      } finally {
        await launchHome(driver);
        if (ownedId.length > 0) await liveFiles().removeIfExists(`${ownedId}.json`);
      }
    });

    it('TC012_injected_save_failure_preserves_session_on_device', 0, async () => {
      const controller = new AppController(new FailedSaveRepository(), new FixedClock(TEST_TIME),
        new UniqueIdSource(new FixedIdSource()));
      try {
        await controller.reloadPlans();
        controller.openNewSpace();
        controller.chooseTemplate('dorm');
        controller.createPlan();
        controller.edit((store: EditorStore) => store.add('plant'));
        const original = controller.view().editor.plan;
        controller.requestLeave();
        controller.resolveLeave('save');
        await controller.saveCurrent('失败后留页');
        const state = controller.view();
        expect(state.screen).assertEqual('editor');
        expect(state.saveDialog.isVisible).assertTrue();
        expect(state.saveDialog.draftName).assertEqual('失败后留页');
        expect(state.editor.plan.id).assertEqual(original.id);
        expect(state.editor.plan.items[0].id).assertEqual(original.items[0].id);
        expect(state.editor.isSaving).assertFalse();
        expect(state.editor.isDirty).assertTrue();
      } finally {
        controller.dispose();
      }
    });
  });
}

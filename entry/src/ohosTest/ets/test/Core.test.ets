import { describe, expect, it } from '@ohos/hypium';
import { EditorEngine } from '../../../main/ets/domain/EditorEngine';
import { LayoutValidator } from '../../../main/ets/domain/LayoutValidator';
import { Geometry } from '../../../main/ets/domain/Geometry';
import { FixedClock, FixedIdSource } from '../../../main/ets/platform/Ids';
import { TemplateCatalog } from '../../../main/ets/catalog/TemplateCatalog';
import { ItemCatalog } from '../../../main/ets/catalog/ItemCatalog';
import { PlacedItem } from '../../../main/ets/model/SpacePlan';
import { Validation } from '../../../main/ets/model/Validation';

export const TEST_TIME: string = '2026-11-09T12:00:00.000Z';

export function editor(template: string = 'dorm'): EditorEngine {
  const result = EditorEngine.create(template, new FixedClock(TEST_TIME), new FixedIdSource());
  expect(result.ok).assertTrue();
  if (result.value === undefined) {
    throw new Error('Unable to create test editor');
  }
  return result.value;
}

export default function coreTests(): void {
  describe('SpaceStudioCore', () => {
    it('TC001_instances_selection_and_move_are_isolated', 0, () => {
      const engine = editor();
      engine.add('chair');
      const first = engine.view().selectedItemId;
      engine.add('chair');
      const second = engine.view().selectedItemId;
      expect(first === second).assertFalse();
      engine.move(first, 80, 100);
      expect(engine.view().plan.items[1].x).assertEqual(300);
      expect(engine.view().plan.items[0].x).assertEqual(80);
      expect(engine.view().selectedItemId).assertEqual(second);
    });

    it('TC002_scale_limits_invalid_values_and_four_rotations', 0, () => {
      const engine = editor();
      engine.add('bed');
      const id = engine.view().selectedItemId;
      engine.scaleBy(id, -100);
      expect(engine.selectedItem()?.scale).assertEqual(0.5);
      engine.scaleBy(id, 100);
      expect(engine.selectedItem()?.scale).assertEqual(2);
      expect(engine.transform(id, Number.NaN, 90).ok).assertFalse();
      expect(engine.transform(id, 1, 45).ok).assertFalse();
      for (let index = 0; index < 4; index++) {
        engine.rotate(id, 90);
      }
      expect(engine.selectedItem()?.rotation).assertEqual(0);
    });

    it('TC003_five_edit_types_undo_redo_and_branch', 0, () => {
      const engine = editor();
      engine.add('desk');
      const id = engine.view().selectedItemId;
      engine.move(id, 100, 100);
      engine.scaleBy(id, 0.1);
      engine.rotate(id, 90);
      engine.remove(id);
      for (let step = 0; step < 5; step++) {
        engine.undo();
      }
      expect(engine.view().plan.items.length).assertEqual(0);
      for (let step = 0; step < 5; step++) {
        engine.redo();
      }
      expect(engine.view().plan.items.length).assertEqual(0);
      engine.undo();
      expect(engine.selectedItem()?.rotation).assertEqual(90);
      engine.move(id, 120, 100);
      expect(engine.canRedo()).assertFalse();
      const copy = engine.view();
      copy.plan.items[0].x = 0;
      expect(engine.view().plan.items[0].x).assertEqual(120);
    });

    it('TC003_history_capacity_and_one_drag_transaction', 0, () => {
      const engine = editor();
      engine.add('plant');
      const id = engine.view().selectedItemId;
      for (let x = 1; x <= 60; x++) {
        engine.move(id, x, 100);
      }
      for (let count = 0; count < 50; count++) {
        engine.undo();
      }
      expect(engine.canUndo()).assertFalse();
      expect(engine.view().plan.items[0].x).assertEqual(10);
      engine.beginDrag(id);
      engine.updateDrag(20, 10);
      engine.updateDrag(30, 15);
      engine.endDrag();
      expect(engine.view().plan.items[0].x).assertEqual(40);
      engine.undo();
      expect(engine.view().plan.items[0].x).assertEqual(10);
    });

    it('TC004_footprint_tolerance_threshold_and_unique_pairs', 0, () => {
      const template = TemplateCatalog.find('dorm');
      if (template === undefined) throw new Error('Missing dorm template');
      const bed = new PlacedItem('bed', 'bed', 200, 150, 120, 200, 1, 90);
      expect(Geometry.itemRect(bed).x).assertEqual(100);
      expect(Geometry.itemRect(bed).y).assertEqual(90);
      const a = new PlacedItem('a', 'chair', 25, 25, 50, 50, 1, 0);
      const b = new PlacedItem('b', 'chair', 74, 74, 50, 50, 1, 0);
      expect(LayoutValidator.check(template, [a, b]).length).assertEqual(0);
      b.x = 73;
      b.y = 73;
      expect(LayoutValidator.check(template, [a, b]).length).assertEqual(1);
      a.x = 24.9995;
      expect(LayoutValidator.check(template, [a]).length).assertEqual(0);
      a.x = 24.998;
      expect(LayoutValidator.check(template, [a]).length).assertEqual(1);
      const many: PlacedItem[] = [];
      for (let index = 0; index < 30; index++) {
        many.push(new PlacedItem(`i${index}`, 'chair', 100, 100, 50, 50, 1, 0));
      }
      expect(LayoutValidator.check(template, many).length).assertEqual(435);
    });

    it('TC005_two_templates_six_types_and_independent_catalogs', 0, () => {
      const templates = TemplateCatalog.list();
      expect(templates.length).assertEqual(2);
      expect(TemplateCatalog.find('dorm')?.width).assertEqual(600);
      expect(TemplateCatalog.find('booth')?.height).assertEqual(300);
      const types = ItemCatalog.list();
      expect(types.length).assertEqual(6);
      types[0].baseWidth = 0;
      expect(ItemCatalog.list()[0].baseWidth > 0).assertTrue();
      for (let index = 0; index < templates.length; index++) {
        const engine = editor(templates[index].id);
        for (let type = 0; type < types.length; type++) engine.add(types[type].id);
        expect(engine.view().plan.items.length).assertEqual(6);
      }
    });

    it('TC010_unicode_names_and_saved_snapshot', 0, () => {
      expect(Validation.isValidName('   ')).assertFalse();
      expect(Validation.isValidName('😀'.repeat(30))).assertTrue();
      expect(Validation.isValidName('😀'.repeat(31))).assertFalse();
      const engine = editor();
      engine.add('chair');
      const candidate = engine.prepareSave('  设备方案  ');
      expect(candidate.value?.name).assertEqual('设备方案');
      expect(engine.currentPlan().name).assertEqual('');
      if (candidate.value === undefined) throw new Error('Save candidate missing');
      expect(engine.beginSave()).assertTrue();
      engine.acceptSave(candidate.value);
      expect(engine.view().isDirty).assertFalse();
      engine.undo();
      expect(engine.view().isDirty).assertTrue();
    });
  });
}

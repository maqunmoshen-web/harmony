import { Conflict, ConflictKind, PlacedItem, SpaceConstants, SpaceTemplate } from '../model/SpacePlan';
import { Geometry } from './Geometry';

export class LayoutValidator {
  static check(template: SpaceTemplate, items: PlacedItem[]): Conflict[] {
    const conflicts: Conflict[] = [];
    const tolerance = SpaceConstants.BOUND_TOLERANCE;

    for (let i = 0; i < items.length; i++) {
      const rect = Geometry.itemRect(items[i]);
      const outside = rect.x < -tolerance ||
        rect.y < -tolerance ||
        rect.right > template.width + tolerance ||
        rect.bottom > template.height + tolerance;
      if (outside) {
        conflicts.push(new Conflict(ConflictKind.OUT_OF_BOUNDS, [items[i].id]));
      }
    }

    for (let i = 0; i < items.length; i++) {
      const a = Geometry.itemRect(items[i]);
      for (let j = i + 1; j < items.length; j++) {
        const b = Geometry.itemRect(items[j]);
        if (Geometry.overlapArea(a, b) > SpaceConstants.OVERLAP_THRESHOLD) {
          conflicts.push(new Conflict(ConflictKind.OVERLAP, [items[i].id, items[j].id]));
        }
      }
    }
    return conflicts;
  }

  static outOfBoundsCount(conflicts: Conflict[]): number {
    let count = 0;
    for (let i = 0; i < conflicts.length; i++) {
      if (conflicts[i].kind === ConflictKind.OUT_OF_BOUNDS) {
        count += 1;
      }
    }
    return count;
  }

  static overlapCount(conflicts: Conflict[]): number {
    let count = 0;
    for (let i = 0; i < conflicts.length; i++) {
      if (conflicts[i].kind === ConflictKind.OVERLAP) {
        count += 1;
      }
    }
    return count;
  }

  static itemsInConflict(conflicts: Conflict[], itemId: string): Conflict[] {
    const result: Conflict[] = [];
    for (let i = 0; i < conflicts.length; i++) {
      if (conflicts[i].itemIds.indexOf(itemId) >= 0) {
        result.push(conflicts[i]);
      }
    }
    return result;
  }
}

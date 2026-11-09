import { Conflict, ConflictKind, PlacedItem, SpaceConstants, SpaceTemplate } from '../model/SpacePlan';
import { Geometry, Rect } from './Geometry';

export class LayoutValidator {
  static check(template: SpaceTemplate, items: PlacedItem[]): Conflict[] {
    const conflicts: Conflict[] = [];
    const tolerance = SpaceConstants.BOUND_TOLERANCE;
    const footprints: Rect[] = [];

    for (let i = 0; i < items.length; i++) {
      const rect = Geometry.itemRect(items[i]);
      footprints.push(rect);
      const outside = rect.x < -tolerance ||
        rect.y < -tolerance ||
        rect.right > template.width + tolerance ||
        rect.bottom > template.height + tolerance;
      if (outside) {
        conflicts.push(new Conflict(ConflictKind.OUT_OF_BOUNDS, [items[i].id]));
      }
    }

    for (let i = 0; i < items.length; i++) {
      for (let j = i + 1; j < items.length; j++) {
        if (Geometry.overlapArea(footprints[i], footprints[j]) > SpaceConstants.OVERLAP_THRESHOLD) {
          const firstId = items[i].id < items[j].id ? items[i].id : items[j].id;
          const secondId = items[i].id < items[j].id ? items[j].id : items[i].id;
          conflicts.push(new Conflict(ConflictKind.OVERLAP, [firstId, secondId]));
        }
      }
    }
    // Painting order controls selection, not validation. Canonical ID ordering
    // keeps warnings identical after a layout is reordered or loaded again.
    conflicts.sort((a: Conflict, b: Conflict): number => {
      if (a.kind !== b.kind) {
        return a.kind < b.kind ? -1 : 1;
      }
      for (let i = 0; i < Math.min(a.itemIds.length, b.itemIds.length); i++) {
        if (a.itemIds[i] !== b.itemIds[i]) {
          return a.itemIds[i] < b.itemIds[i] ? -1 : 1;
        }
      }
      return a.itemIds.length - b.itemIds.length;
    });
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

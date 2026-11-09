import { Conflict, ConflictKind, PlacedItem, SpacePlan, SpaceTemplate } from '../model/SpacePlan';
import { Geometry, Rect, Viewport } from '../domain/Geometry';
import { SceneColors } from '../theme/Tokens';
import { ItemGlyph } from './ItemGlyph';

/** Draws the floor plan, furniture, warnings and selection for both the editor
 * Canvas and the small previews. Everything is painted in world units after a
 * single viewport transform, so the same code serves every screen size. */
export class SceneRenderer {
  static draw(ctx: CanvasRenderingContext2D, plan: SpacePlan, template: SpaceTemplate,
    viewport: Viewport, selectedId: string, conflicts: Conflict[], preview: boolean): void {
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.setLineDash([]);
    if (Number.isFinite(viewport.canvasWidth) && Number.isFinite(viewport.canvasHeight) &&
      viewport.canvasWidth > 0 && viewport.canvasHeight > 0) {
      ctx.clearRect(0, 0, viewport.canvasWidth, viewport.canvasHeight);
    }
    if (!viewport.valid) {
      return;
    }
    const s = viewport.scale;

    ctx.save();
    ctx.translate(viewport.offsetX, viewport.offsetY);
    ctx.scale(s, s);

    SceneRenderer.drawRoom(ctx, template, s, preview);
    SceneRenderer.drawItems(ctx, plan.items, s, preview);
    if (!preview) {
      SceneRenderer.drawConflicts(ctx, plan.items, conflicts, s);
      SceneRenderer.drawSelection(ctx, plan.items, selectedId, s);
    }
    ctx.restore();
  }

  private static drawRoom(ctx: CanvasRenderingContext2D, template: SpaceTemplate, s: number,
    preview: boolean): void {
    const w = template.width;
    const h = template.height;
    const wall = (preview ? 1.8 : 2.4) / s;

    // Paper floor.
    ctx.fillStyle = SceneColors.roomFill;
    ItemGlyph.roundRect(ctx, 0, 0, w, h, 6);
    ctx.fill();

    // Soft grid, clipped to the floor.
    ctx.save();
    ctx.beginPath();
    ctx.rect(0, 0, w, h);
    ctx.clip();
    ctx.strokeStyle = SceneColors.grid;
    ctx.lineWidth = 0.8 / s;
    ctx.globalAlpha = preview ? 0.55 : 0.9;
    const step = 50;
    for (let x = step; x < w; x += step) {
      ctx.beginPath();
      ctx.moveTo(x, 0);
      ctx.lineTo(x, h);
      ctx.stroke();
    }
    for (let y = step; y < h; y += step) {
      ctx.beginPath();
      ctx.moveTo(0, y);
      ctx.lineTo(w, y);
      ctx.stroke();
    }
    ctx.globalAlpha = 1;
    ctx.restore();

    // Walls.
    ctx.strokeStyle = SceneColors.roomWall;
    ctx.lineWidth = wall;
    ctx.lineJoin = 'round';
    ItemGlyph.roundRect(ctx, 0, 0, w, h, 6);
    ctx.stroke();

    if (template.id === 'dorm') {
      SceneRenderer.drawDormOpenings(ctx, w, h, s);
    } else {
      SceneRenderer.drawBoothOpening(ctx, w, h, s);
    }
  }

  private static drawDormOpenings(ctx: CanvasRenderingContext2D, w: number, h: number,
    s: number): void {
    const wall = 2.4 / s;
    const gap = (x1: number, y1: number, x2: number, y2: number): void => {
      ctx.strokeStyle = SceneColors.roomFill;
      ctx.lineWidth = wall + 1.2 / s;
      ctx.beginPath();
      ctx.moveTo(x1, y1);
      ctx.lineTo(x2, y2);
      ctx.stroke();
    };

    // Door on the bottom wall, swinging into the room.
    gap(424, h, 524, h);
    ctx.strokeStyle = SceneColors.doorArc;
    ctx.lineWidth = 1.2 / s;
    ctx.beginPath();
    ctx.moveTo(424, h);
    ctx.lineTo(424, h - 96);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(424, h, 96, -Math.PI / 2, 0);
    ctx.stroke();

    // Window on the top wall.
    gap(176, 0, 316, 0);
    ctx.strokeStyle = SceneColors.roomWall;
    ctx.lineWidth = 1.4 / s;
    ctx.beginPath();
    ctx.moveTo(176, 2.5 / s);
    ctx.lineTo(316, 2.5 / s);
    ctx.stroke();
    ctx.strokeStyle = SceneColors.doorArc;
    ctx.lineWidth = 1 / s;
    ctx.beginPath();
    ctx.moveTo(176, -1 / s);
    ctx.lineTo(316, -1 / s);
    ctx.stroke();

    // Small window on the right wall.
    gap(w, 96, w, 206);
    ctx.strokeStyle = SceneColors.roomWall;
    ctx.lineWidth = 1.4 / s;
    ctx.beginPath();
    ctx.moveTo(w - 2.5 / s, 96);
    ctx.lineTo(w - 2.5 / s, 206);
    ctx.stroke();
  }

  private static drawBoothOpening(ctx: CanvasRenderingContext2D, w: number, h: number,
    s: number): void {
    const gapStart = w / 2 - 55;
    const gapEnd = w / 2 + 55;
    ctx.strokeStyle = SceneColors.roomFill;
    ctx.lineWidth = 4 / s;
    ctx.beginPath();
    ctx.moveTo(gapStart, h);
    ctx.lineTo(gapEnd, h);
    ctx.stroke();

    // Entrance guide.
    ctx.strokeStyle = SceneColors.doorArc;
    ctx.lineWidth = 1 / s;
    ctx.setLineDash([4 / s, 4 / s]);
    ctx.beginPath();
    ctx.moveTo(gapStart, h);
    ctx.lineTo(gapStart + 20, h - 36);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(gapEnd, h);
    ctx.lineTo(gapEnd - 20, h - 36);
    ctx.stroke();
    ctx.setLineDash([]);

    // Arrow pointing into the booth.
    ctx.fillStyle = SceneColors.doorArc;
    ctx.beginPath();
    ctx.moveTo(w / 2, h - 54);
    ctx.lineTo(w / 2 - 12, h - 32);
    ctx.lineTo(w / 2 + 12, h - 32);
    ctx.closePath();
    ctx.fill();
  }

  private static drawItems(ctx: CanvasRenderingContext2D, items: PlacedItem[], s: number,
    preview: boolean): void {
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const rect = Geometry.itemRect(item);

      if (!preview) {
        ctx.fillStyle = 'rgba(44, 46, 38, 0.08)';
        ItemGlyph.roundRect(ctx, rect.x + 2 / s, rect.y + 3.5 / s, rect.width, rect.height, 5);
        ctx.fill();
      }

      ctx.save();
      ctx.translate(item.x, item.y);
      ctx.rotate(item.rotation * Math.PI / 180);
      ctx.scale(item.scale, item.scale);
      ItemGlyph.draw(ctx, item.typeId, item.baseWidth, item.baseHeight, 1);
      ctx.restore();
    }
  }

  private static drawSelection(ctx: CanvasRenderingContext2D, items: PlacedItem[],
    selectedId: string, s: number): void {
    if (selectedId.length === 0) {
      return;
    }
    for (let i = 0; i < items.length; i++) {
      if (items[i].id !== selectedId) {
        continue;
      }
      const rect = Geometry.itemRect(items[i]);
      const pad = 5 / s;
      ctx.strokeStyle = SceneColors.selection;
      ctx.lineWidth = 1.8 / s;
      ItemGlyph.roundRect(ctx, rect.x - pad, rect.y - pad, rect.width + pad * 2,
        rect.height + pad * 2, 4 / s);
      ctx.stroke();

      const handle = 5 / s;
      ctx.fillStyle = '#FFFFFF';
      const corners: number[][] = [
        [rect.x - pad, rect.y - pad],
        [rect.right + pad, rect.y - pad],
        [rect.x - pad, rect.bottom + pad],
        [rect.right + pad, rect.bottom + pad]
      ];
      for (let c = 0; c < corners.length; c++) {
        ctx.beginPath();
        ctx.arc(corners[c][0], corners[c][1], handle / 2, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
      }
      return;
    }
  }

  private static drawConflicts(ctx: CanvasRenderingContext2D, items: PlacedItem[],
    conflicts: Conflict[], s: number): void {
    if (conflicts.length === 0) {
      return;
    }
    const marked: string[] = [];
    for (let i = 0; i < conflicts.length; i++) {
      const conflict = conflicts[i];
      for (let j = 0; j < conflict.itemIds.length; j++) {
        if (marked.indexOf(conflict.itemIds[j]) < 0) {
          marked.push(conflict.itemIds[j]);
        }
      }
    }

    for (let i = 0; i < items.length; i++) {
      if (marked.indexOf(items[i].id) < 0) {
        continue;
      }
      const rect = Geometry.itemRect(items[i]);
      ctx.strokeStyle = SceneColors.conflict;
      ctx.lineWidth = 1.8 / s;
      ctx.setLineDash([5 / s, 4 / s]);
      ItemGlyph.roundRect(ctx, rect.x - 2 / s, rect.y - 2 / s, rect.width + 4 / s,
        rect.height + 4 / s, 4 / s);
      ctx.stroke();
      ctx.setLineDash([]);

      ctx.fillStyle = SceneColors.conflict;
      ctx.beginPath();
      ctx.arc(rect.right + 1 / s, rect.y - 6 / s, 6.5 / s, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#FFFFFF';
      ctx.fillRect(rect.right - 0.6 / s, rect.y - 9.5 / s, 1.4 / s, 4.2 / s);
      ctx.beginPath();
      ctx.arc(rect.right + 0.1 / s, rect.y - 3.4 / s, 0.9 / s, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  static drawEmptyRoom(ctx: CanvasRenderingContext2D, template: SpaceTemplate, viewport: Viewport,
    conflicts: Conflict[]): void {
    const plan = new SpacePlan(1, 'preview', '', template.id, [], '', '');
    SceneRenderer.draw(ctx, plan, template, viewport, '', conflicts, true);
  }

  static rectFor(item: PlacedItem): Rect {
    return Geometry.itemRect(item);
  }

  static conflictKindLabel(conflict: Conflict): string {
    return conflict.kind === ConflictKind.OUT_OF_BOUNDS ? '越界' : '重叠';
  }
}

import { SceneColors } from '../theme/Tokens';

/** Furniture glyphs drawn around the origin, in base (unscaled) world units. */
export class ItemGlyph {
  static draw(ctx: CanvasRenderingContext2D, typeId: string, width: number, height: number,
    unit: number): void {
    if (typeId === 'bed') {
      ItemGlyph.drawBed(ctx, width, height, unit);
    } else if (typeId === 'desk') {
      ItemGlyph.drawDesk(ctx, width, height, unit);
    } else if (typeId === 'chair') {
      ItemGlyph.drawChair(ctx, width, height, unit);
    } else if (typeId === 'cabinet') {
      ItemGlyph.drawCabinet(ctx, width, height, unit);
    } else if (typeId === 'display') {
      ItemGlyph.drawDisplay(ctx, width, height, unit);
    } else if (typeId === 'plant') {
      ItemGlyph.drawPlant(ctx, width, height, unit);
    } else {
      ItemGlyph.roundRect(ctx, -width / 2, -height / 2, width, height, 4 * unit);
      ctx.fillStyle = SceneColors.cabinet;
      ctx.fill();
    }
  }

  static roundRect(ctx: CanvasRenderingContext2D, x: number, y: number, width: number,
    height: number, radius: number): void {
    const r = Math.min(radius, width / 2, height / 2);
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.lineTo(x + width - r, y);
    ctx.arcTo(x + width, y, x + width, y + r, r);
    ctx.lineTo(x + width, y + height - r);
    ctx.arcTo(x + width, y + height, x + width - r, y + height, r);
    ctx.lineTo(x + r, y + height);
    ctx.arcTo(x, y + height, x, y + height - r, r);
    ctx.lineTo(x, y + r);
    ctx.arcTo(x, y, x + r, y, r);
    ctx.closePath();
  }

  private static drawBed(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.bed;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, h, 6 * unit);
    ctx.fill();

    // Headboard and pillow at the top edge (the object's local up direction).
    ctx.fillStyle = SceneColors.bedDetail;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, 10 * unit, 5 * unit);
    ctx.fill();

    ctx.fillStyle = '#F4EEE1';
    ItemGlyph.roundRect(ctx, -w * 0.33, -h / 2 + 18 * unit, w * 0.66, 34 * unit, 8 * unit);
    ctx.fill();

    ctx.strokeStyle = SceneColors.bedDetail;
    ctx.lineWidth = 1.2 * unit;
    ctx.beginPath();
    ctx.moveTo(-w / 2 + 8 * unit, h * 0.12);
    ctx.lineTo(w / 2 - 8 * unit, h * 0.12);
    ctx.stroke();
  }

  private static drawDesk(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.desk;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, h, 4 * unit);
    ctx.fill();

    ctx.strokeStyle = SceneColors.deskDetail;
    ctx.lineWidth = 1.2 * unit;
    ctx.beginPath();
    ctx.moveTo(-w / 2 + 10 * unit, -h / 2 + 9 * unit);
    ctx.lineTo(w / 2 - 10 * unit, -h / 2 + 9 * unit);
    ctx.stroke();

    // Drawer handle.
    ctx.beginPath();
    ctx.moveTo(w * 0.18, 4 * unit);
    ctx.lineTo(w * 0.36, 4 * unit);
    ctx.stroke();
  }

  private static drawChair(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.chair;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, h, 8 * unit);
    ctx.fill();

    ctx.fillStyle = SceneColors.chairDetail;
    ItemGlyph.roundRect(ctx, -w / 2 + 4 * unit, -h / 2 + 4 * unit, w - 8 * unit, 9 * unit, 4 * unit);
    ctx.fill();

    ctx.strokeStyle = SceneColors.chairDetail;
    ctx.lineWidth = 1 * unit;
    ctx.beginPath();
    ctx.moveTo(-w / 2 + 6 * unit, h / 2 - 6 * unit);
    ctx.lineTo(w / 2 - 6 * unit, h / 2 - 6 * unit);
    ctx.stroke();
  }

  private static drawCabinet(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.cabinet;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, h, 4 * unit);
    ctx.fill();

    ctx.strokeStyle = SceneColors.cabinetDetail;
    ctx.lineWidth = 1.1 * unit;
    ctx.beginPath();
    ctx.moveTo(0, -h / 2 + 3 * unit);
    ctx.lineTo(0, h / 2 - 3 * unit);
    ctx.stroke();

    ctx.fillStyle = SceneColors.cabinetDetail;
    ctx.beginPath();
    ctx.arc(-4 * unit, 0, 1.6 * unit, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(4 * unit, 0, 1.6 * unit, 0, Math.PI * 2);
    ctx.fill();
  }

  private static drawDisplay(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.display;
    ItemGlyph.roundRect(ctx, -w / 2, -h / 2, w, h, 4 * unit);
    ctx.fill();

    ctx.strokeStyle = SceneColors.displayDetail;
    ctx.lineWidth = 1 * unit;
    for (let i = 1; i <= 2; i++) {
      const y = -h / 2 + (h / 3) * i;
      ctx.beginPath();
      ctx.moveTo(-w / 2 + 5 * unit, y);
      ctx.lineTo(w / 2 - 5 * unit, y);
      ctx.stroke();
    }
    // Small objects on the middle shelf.
    ctx.fillStyle = SceneColors.plant;
    ctx.beginPath();
    ctx.arc(-w * 0.2, 0, 4 * unit, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = SceneColors.deskDetail;
    ItemGlyph.roundRect(ctx, w * 0.05, -6 * unit, 12 * unit, 12 * unit, 2 * unit);
    ctx.fill();
  }

  private static drawPlant(ctx: CanvasRenderingContext2D, width: number, height: number,
    unit: number): void {
    const w = width;
    const h = height;
    ctx.fillStyle = SceneColors.pot;
    ItemGlyph.roundRect(ctx, -w * 0.28, h * 0.08, w * 0.56, h * 0.34, 4 * unit);
    ctx.fill();

    ctx.fillStyle = SceneColors.plant;
    ctx.beginPath();
    ctx.arc(0, -h * 0.08, w * 0.3, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = SceneColors.plantDetail;
    ctx.beginPath();
    ctx.arc(-w * 0.16, -h * 0.02, w * 0.16, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(w * 0.14, -h * 0.16, w * 0.14, 0, Math.PI * 2);
    ctx.fill();

    ctx.strokeStyle = SceneColors.plantDetail;
    ctx.lineWidth = 1 * unit;
    ctx.beginPath();
    ctx.moveTo(0, -h * 0.3);
    ctx.lineTo(0, h * 0.08);
    ctx.stroke();
  }
}

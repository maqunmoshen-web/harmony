import { PlacedItem, SpaceTemplate } from '../model/SpacePlan';

export class Point {
  x: number;
  y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

export class Rect {
  x: number;
  y: number;
  width: number;
  height: number;

  constructor(x: number, y: number, width: number, height: number) {
    this.x = x;
    this.y = y;
    this.width = width;
    this.height = height;
  }

  get right(): number {
    return this.x + this.width;
  }

  get bottom(): number {
    return this.y + this.height;
  }

  get centerX(): number {
    return this.x + this.width / 2;
  }

  get centerY(): number {
    return this.y + this.height / 2;
  }
}

/** Axis-aligned footprints. Rotations are limited to multiples of 90°, so the
 * footprint is simply the scaled base box with swapped sides at 90°/270°. */
export class Geometry {
  static itemRect(item: PlacedItem): Rect {
    const scaledWidth = item.baseWidth * item.scale;
    const scaledHeight = item.baseHeight * item.scale;
    const swapped = item.rotation === 90 || item.rotation === 270;
    const width = swapped ? scaledHeight : scaledWidth;
    const height = swapped ? scaledWidth : scaledHeight;
    return new Rect(item.x - width / 2, item.y - height / 2, width, height);
  }

  static templateRect(template: SpaceTemplate): Rect {
    return new Rect(0, 0, template.width, template.height);
  }

  static contains(rect: Rect, x: number, y: number): boolean {
    return x >= rect.x && x <= rect.right && y >= rect.y && y <= rect.bottom;
  }

  static overlapArea(a: Rect, b: Rect): number {
    const left = Math.max(a.x, b.x);
    const right = Math.min(a.right, b.right);
    const top = Math.max(a.y, b.y);
    const bottom = Math.min(a.bottom, b.bottom);
    if (right <= left || bottom <= top) {
      return 0;
    }
    return (right - left) * (bottom - top);
  }

  /** Topmost instance at a world point (items array order = painting order). */
  static hitTest(items: PlacedItem[], x: number, y: number): PlacedItem | undefined {
    for (let i = items.length - 1; i >= 0; i--) {
      const item = items[i];
      if (Geometry.contains(Geometry.itemRect(item), x, y)) {
        return item;
      }
    }
    return undefined;
  }

  /** Clamp the centre to the template so the object stays reachable, matching
   * the documented rule: edges may still overflow and trigger a warning. */
  static clampCenter(template: SpaceTemplate, x: number, y: number): Point {
    const clampedX = Math.min(Math.max(x, 0), template.width);
    const clampedY = Math.min(Math.max(y, 0), template.height);
    return new Point(clampedX, clampedY);
  }
}

/** Fits a logical template into a canvas area, in vp. */
export class Viewport {
  canvasWidth: number;
  canvasHeight: number;
  padding: number;
  scale: number;
  offsetX: number;
  offsetY: number;
  valid: boolean;

  constructor(canvasWidth: number, canvasHeight: number, padding: number, scale: number,
    offsetX: number, offsetY: number, valid: boolean) {
    this.canvasWidth = canvasWidth;
    this.canvasHeight = canvasHeight;
    this.padding = padding;
    this.scale = scale;
    this.offsetX = offsetX;
    this.offsetY = offsetY;
    this.valid = valid;
  }

  static fit(template: SpaceTemplate, canvasWidth: number, canvasHeight: number,
    padding: number): Viewport {
    if (!Number.isFinite(canvasWidth) || !Number.isFinite(canvasHeight) ||
      !Number.isFinite(padding) || padding < 0 ||
      !Number.isFinite(template.width) || !Number.isFinite(template.height) ||
      template.width <= 0 || template.height <= 0) {
      return new Viewport(0, 0, 0, 1, 0, 0, false);
    }
    const usableWidth = canvasWidth - padding * 2;
    const usableHeight = canvasHeight - padding * 2;
    if (usableWidth <= 0 || usableHeight <= 0) {
      return new Viewport(canvasWidth, canvasHeight, padding, 1, 0, 0, false);
    }
    const scale = Math.min(usableWidth / template.width, usableHeight / template.height);
    if (!(scale > 0) || !Number.isFinite(scale)) {
      return new Viewport(canvasWidth, canvasHeight, padding, 1, 0, 0, false);
    }
    const offsetX = (canvasWidth - template.width * scale) / 2;
    const offsetY = (canvasHeight - template.height * scale) / 2;
    return new Viewport(canvasWidth, canvasHeight, padding, scale, offsetX, offsetY, true);
  }

  toCanvasX(worldX: number): number {
    return this.offsetX + worldX * this.scale;
  }

  toCanvasY(worldY: number): number {
    return this.offsetY + worldY * this.scale;
  }

  toWorldX(canvasX: number): number {
    return (canvasX - this.offsetX) / this.scale;
  }

  toWorldY(canvasY: number): number {
    return (canvasY - this.offsetY) / this.scale;
  }
}

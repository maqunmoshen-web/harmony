import { PlacedItem } from '../model/SpacePlan';
import { Geometry, Point, Viewport } from '../domain/Geometry';

/** Pure input arbitration. Inputs are Canvas-local vp, including Pan's
 * cumulative offsets. Only the frozen viewport scale is applied to a drag. */
export class InputAdapter {
  private candidateId: string = '';
  private scale: number = 1;
  private hasPress: boolean = false;
  private panConsumed: boolean = false;
  private dragging: boolean = false;

  pointerDown(items: PlacedItem[], viewport: Viewport, xVp: number, yVp: number): void {
    this.cancel();
    if (!viewport.valid || !Number.isFinite(xVp) || !Number.isFinite(yVp) ||
      xVp < 0 || xVp > viewport.canvasWidth || yVp < 0 || yVp > viewport.canvasHeight) {
      return;
    }
    const hit = Geometry.hitTest(items, viewport.toWorldX(xVp), viewport.toWorldY(yVp));
    this.candidateId = hit === undefined ? '' : hit.id;
    this.scale = viewport.scale;
    this.hasPress = true;
    this.panConsumed = false;
  }

  beginPan(): string | undefined {
    if (!this.hasPress || this.panConsumed) {
      return undefined;
    }
    this.panConsumed = true;
    if (this.candidateId.length === 0) {
      return undefined;
    }
    this.dragging = true;
    return this.candidateId;
  }

  cumulativeDelta(offsetXVp: number, offsetYVp: number): Point | undefined {
    if (!this.dragging || !Number.isFinite(offsetXVp) || !Number.isFinite(offsetYVp)) {
      return undefined;
    }
    const x = offsetXVp / this.scale;
    const y = offsetYVp / this.scale;
    return Number.isFinite(x) && Number.isFinite(y) ? new Point(x, y) : undefined;
  }

  isDragging(): boolean {
    return this.dragging;
  }

  endPan(): boolean {
    const wasDragging = this.dragging;
    this.dragging = false;
    this.hasPress = false;
    return wasDragging;
  }

  cancel(): boolean {
    const wasDragging = this.dragging;
    this.candidateId = '';
    this.dragging = false;
    this.hasPress = false;
    this.panConsumed = true;
    return wasDragging;
  }

  /** Undefined means ignored input. An empty id is a valid blank tap. A Pan
   * cannot become a click afterward, regardless of callback ordering. */
  consumeTap(): string | undefined {
    if (!this.hasPress || this.panConsumed) {
      return undefined;
    }
    this.hasPress = false;
    return this.candidateId;
  }
}

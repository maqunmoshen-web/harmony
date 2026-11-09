import { SpacePlan, SpaceTemplate } from '../model/SpacePlan';
import { Viewport } from '../domain/Geometry';
import { SceneRenderer } from './SceneRenderer';

/** Previews use the same item order, geometry and glyphs as the editor, with
 * no selection or editing decorations and no mutation of the saved plan. */
export class PreviewRenderer {
  static draw(context: CanvasRenderingContext2D, plan: SpacePlan,
    template: SpaceTemplate, viewport: Viewport): void {
    SceneRenderer.draw(context, plan, template, viewport, '', [], true);
  }
}

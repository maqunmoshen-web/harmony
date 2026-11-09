import { PlacedItem, SpacePlan } from '../model/SpacePlan';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Viewport } from '../domain/Geometry';
import { SceneRenderer } from '../render/SceneRenderer';

@Component
export struct PreviewCanvas {
  @Prop @Watch('scheduleDraw') plan: SpacePlan =
    new SpacePlan(1, 'preview', '', 'dorm', [], '', '');
  @Prop @Watch('scheduleDraw') templateId: string = 'dorm';
  @State canvasWidth: number = 0;
  @State canvasHeight: number = 0;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private scheduleDraw(): void {
    if (this.ready) {
      this.draw();
    }
  }

  private draw(): void {
    if (!this.ready || this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const template = TemplateCatalog.find(this.templateId);
    if (template === undefined) {
      return;
    }
    const viewport = Viewport.fit(template, this.canvasWidth, this.canvasHeight, 8);
    SceneRenderer.draw(this.context, this.plan, template, viewport, '', [], true);
  }

  build() {
    Canvas(this.context)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.canvasWidth = Number(newValue.width);
        this.canvasHeight = Number(newValue.height);
        this.draw();
      })
  }
}

/** Convenience builder used by the template cards to show a lived-in layout. */
export class SampleLayouts {
  static forTemplate(templateId: string): SpacePlan {
    const items: PlacedItem[] = [];
    if (templateId === 'dorm') {
      items.push(new PlacedItem('s1', 'bed', 150, 220, 120, 200, 1, 0));
      items.push(new PlacedItem('s2', 'desk', 410, 330, 120, 60, 1, 0));
      items.push(new PlacedItem('s3', 'chair', 410, 262, 50, 50, 1, 0));
      items.push(new PlacedItem('s4', 'plant', 548, 68, 50, 50, 1, 0));
      items.push(new PlacedItem('s5', 'cabinet', 520, 356, 90, 50, 1, 0));
    } else {
      items.push(new PlacedItem('s1', 'display', 100, 80, 100, 45, 1, 0));
      items.push(new PlacedItem('s2', 'display', 300, 80, 100, 45, 1, 0));
      items.push(new PlacedItem('s3', 'plant', 350, 238, 50, 50, 1, 0));
      items.push(new PlacedItem('s4', 'chair', 150, 210, 50, 50, 1, 0));
    }
    return new SpacePlan(1, 'sample', '示例', templateId, items, '', '');
  }
}

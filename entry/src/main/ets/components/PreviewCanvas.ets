import { PlacedItem, SpacePlan } from '../model/SpacePlan';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Viewport } from '../domain/Geometry';
import { PreviewRenderer } from '../render/PreviewRenderer';
import { FrameScheduler } from '../platform/FrameScheduler';

@Component
export struct PreviewCanvas {
  @Prop @Watch('onActiveChanged') active: boolean = true;
  @Prop @Watch('scheduleDraw') plan: SpacePlan =
    new SpacePlan(1, 'preview', '', 'dorm', [], '', '');
  @Prop @Watch('scheduleDraw') templateId: string = 'dorm';
  @State canvasWidth: number = 0;
  @State canvasHeight: number = 0;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private visible: boolean = true;
  private mounted: boolean = true;
  private scheduler: FrameScheduler = new FrameScheduler();

  aboutToAppear(): void {
    this.mounted = true;
    this.scheduler = new FrameScheduler();
    this.scheduler.setActive(this.visible && this.active);
    this.scheduleDraw();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.ready = false;
    this.scheduler.dispose();
  }

  private onActiveChanged(): void {
    this.scheduler.setActive(this.mounted && this.visible && this.active);
    this.scheduleDraw();
  }

  private scheduleDraw(): void {
    if (this.ready) {
      this.scheduler.request(() => {
        this.draw();
      });
    }
  }

  private draw(): void {
    if (!this.ready || !this.mounted || !this.visible || !this.active ||
      this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const template = TemplateCatalog.find(this.templateId);
    if (template === undefined) {
      return;
    }
    const viewport = Viewport.fit(template, this.canvasWidth, this.canvasHeight, 8);
    PreviewRenderer.draw(this.context, this.plan, template, viewport);
  }

  build() {
    Canvas(this.context)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.ready = true;
        this.scheduleDraw();
      })
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.canvasWidth = Number(newValue.width);
        this.canvasHeight = Number(newValue.height);
        this.scheduleDraw();
      })
      .onVisibleAreaChange([0], (isVisible: boolean, currentRatio: number) => {
        this.visible = isVisible;
        this.scheduler.setActive(this.mounted && isVisible && this.active);
        if (isVisible) {
          this.scheduleDraw();
        }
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

import { EditorViewState } from '../model/SpacePlan';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Geometry, Viewport } from '../domain/Geometry';
import { SceneRenderer } from '../render/SceneRenderer';
import { AppColors } from '../theme/Tokens';

@Component
export struct LayoutCanvas {
  @Prop @Watch('onViewChanged') view: EditorViewState = EditorViewState.empty();
  @Prop interactive: boolean = true;
  onSelect: (id: string) => void = () => {};
  onClearSelection: () => void = () => {};
  onItemDragStart: (id: string) => void = () => {};
  onItemDragUpdate: (deltaX: number, deltaY: number) => void = () => {};
  onItemDragEnd: () => void = () => {};
  onItemDragCancel: () => void = () => {};
  @State canvasWidth: number = 0;
  @State canvasHeight: number = 0;
  @State rippleVisible: boolean = false;
  @State rippleX: number = 0;
  @State rippleY: number = 0;
  @State rippleScale: number = 0.5;
  @State rippleOpacity: number = 0;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private downItemId: string = '';
  private dragging: boolean = false;
  private suppressClick: boolean = false;

  private viewport(): Viewport {
    const template = TemplateCatalog.find(this.view.plan.templateId);
    if (template === undefined) {
      return new Viewport(this.canvasWidth, this.canvasHeight, 20, 1, 0, 0, false);
    }
    return Viewport.fit(template, this.canvasWidth, this.canvasHeight, 20);
  }

  private draw(): void {
    if (!this.ready || this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const template = TemplateCatalog.find(this.view.plan.templateId);
    if (template === undefined) {
      return;
    }
    const viewport = Viewport.fit(template, this.canvasWidth, this.canvasHeight, 20);
    SceneRenderer.draw(this.context, this.view.plan, template, viewport,
      this.view.selectedItemId, this.view.conflicts, false);
  }

  private onViewChanged(): void {
    this.draw();
  }

  private hitItem(x: number, y: number): string {
    const viewport = this.viewport();
    if (!viewport.valid) {
      return '';
    }
    const hit = Geometry.hitTest(this.view.plan.items,
      viewport.toWorldX(x), viewport.toWorldY(y));
    return hit === undefined ? '' : hit.id;
  }

  private showRipple(x: number, y: number): void {
    this.rippleX = x;
    this.rippleY = y;
    this.rippleScale = 0.5;
    this.rippleOpacity = 0.75;
    this.rippleVisible = true;
    setTimeout(() => {
      animateTo({ duration: 460, curve: Curve.EaseOut }, () => {
        this.rippleScale = 2.0;
        this.rippleOpacity = 0;
      });
    }, 16);
    setTimeout(() => {
      this.rippleVisible = false;
    }, 500);
  }

  build() {
    Stack() {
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
        .onTouch((event: TouchEvent) => {
          if (!this.interactive || event.touches.length === 0) {
            return;
          }
          if (event.type === TouchType.Down) {
            const point = event.touches[0];
            this.downItemId = this.hitItem(point.x, point.y);
          }
        })
        .gesture(
          PanGesture({ fingers: 1, distance: 4 })
            .onActionStart(() => {
              if (!this.interactive) {
                return;
              }
              if (this.downItemId.length > 0) {
                this.dragging = true;
                this.suppressClick = true;
                this.onItemDragStart(this.downItemId);
              }
            })
            .onActionUpdate((event: GestureEvent) => {
              if (!this.dragging) {
                return;
              }
              const viewport = this.viewport();
              if (!viewport.valid) {
                return;
              }
              this.onItemDragUpdate(event.offsetX / viewport.scale, event.offsetY / viewport.scale);
            })
            .onActionEnd(() => {
              if (this.dragging) {
                this.dragging = false;
                this.onItemDragEnd();
                setTimeout(() => {
                  this.suppressClick = false;
                }, 80);
              }
            })
            .onActionCancel(() => {
              if (this.dragging) {
                this.dragging = false;
                this.onItemDragCancel();
                setTimeout(() => {
                  this.suppressClick = false;
                }, 80);
              }
            })
        )
        .onClick((event: ClickEvent) => {
          if (this.suppressClick) {
            this.suppressClick = false;
            return;
          }
          if (!this.interactive) {
            return;
          }
          const itemId = this.hitItem(event.x, event.y);
          if (itemId.length > 0) {
            this.onSelect(itemId);
          } else {
            this.onClearSelection();
          }
          this.showRipple(event.x, event.y);
        })
        .id('layout-canvas')

      if (this.rippleVisible) {
        Circle()
          .width(48)
          .height(48)
          .fill(AppColors.transparent)
          .stroke(AppColors.accent)
          .strokeWidth(1.4)
          .position({ x: this.rippleX - 24, y: this.rippleY - 24 })
          .scale({ x: this.rippleScale, y: this.rippleScale })
          .opacity(this.rippleOpacity)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
  }
}

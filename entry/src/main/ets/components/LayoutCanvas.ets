import { EditorViewState } from '../model/SpacePlan';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Viewport } from '../domain/Geometry';
import { SceneRenderer } from '../render/SceneRenderer';
import { InputAdapter } from '../render/InputAdapter';
import { FrameScheduler } from '../platform/FrameScheduler';
import { PerformanceProbe } from '../platform/PerformanceProbe';
import { AppColors } from '../theme/Tokens';

@Component
export struct LayoutCanvas {
  @Prop @Watch('onViewChanged') view: EditorViewState = EditorViewState.empty();
  @Prop @Watch('onInteractiveChanged') interactive: boolean = true;
  @Prop @Watch('onActiveChanged') active: boolean = true;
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
  private visible: boolean = true;
  private mounted: boolean = true;
  private input: InputAdapter = new InputAdapter();
  private scheduler: FrameScheduler = new FrameScheduler();
  private inputPlanId: string = '';
  private inputTemplateId: string = '';
  private rippleStartTimer: number = -1;
  private rippleEndTimer: number = -1;
  private measuredInputStart: number = -1;

  aboutToAppear(): void {
    this.mounted = true;
    this.scheduler = new FrameScheduler();
    this.updateScheduling();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.ready = false;
    this.cancelInput();
    this.clearRipple();
    this.scheduler.dispose();
  }

  private canInput(): boolean {
    return this.mounted && this.ready && this.visible && this.active &&
      this.interactive && !this.view.isSaving && this.viewport().valid;
  }

  private updateScheduling(): void {
    this.scheduler.setActive(this.mounted && this.visible && this.active);
    this.scheduleDraw();
  }

  private onActiveChanged(): void {
    if (!this.active) {
      this.cancelInput();
      this.clearRipple();
    }
    this.updateScheduling();
  }

  private onInteractiveChanged(): void {
    if (!this.interactive) {
      this.cancelInput();
    }
  }

  private cancelInput(): void {
    this.measuredInputStart = -1;
    if (this.input.cancel()) {
      this.onItemDragCancel();
    }
  }

  private scheduleDraw(): void {
    if (this.ready) {
      this.scheduler.request(() => {
        this.draw();
      });
    }
  }

  private viewport(): Viewport {
    const template = TemplateCatalog.find(this.view.plan.templateId);
    if (template === undefined) {
      return new Viewport(this.canvasWidth, this.canvasHeight, 20, 1, 0, 0, false);
    }
    return Viewport.fit(template, this.canvasWidth, this.canvasHeight, 20);
  }

  private draw(): void {
    if (!this.ready || !this.mounted || !this.visible || !this.active ||
      this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const template = TemplateCatalog.find(this.view.plan.templateId);
    if (template === undefined) {
      return;
    }
    const viewport = Viewport.fit(template, this.canvasWidth, this.canvasHeight, 20);
    const drawStart = PerformanceProbe.start();
    SceneRenderer.draw(this.context, this.view.plan, template, viewport,
      this.view.selectedItemId, this.view.conflicts, false);
    PerformanceProbe.record(this.view.plan.id, this.view.plan.items.length, this.view.revision,
      drawStart, this.measuredInputStart);
    this.measuredInputStart = -1;
  }

  private onViewChanged(): void {
    if (this.view.isSaving || (this.inputPlanId.length > 0 &&
      (this.inputPlanId !== this.view.plan.id || this.inputTemplateId !== this.view.plan.templateId))) {
      this.cancelInput();
    }
    this.scheduleDraw();
  }

  private updatePan(event: GestureEvent): boolean {
    if (!this.canInput() || !this.input.isDragging()) {
      this.cancelInput();
      return false;
    }
    const delta = this.input.cumulativeDelta(event.offsetX, event.offsetY);
    if (delta === undefined) {
      this.cancelInput();
      return false;
    }
    if (this.measuredInputStart < 0) {
      this.measuredInputStart = PerformanceProbe.start();
    }
    this.onItemDragUpdate(delta.x, delta.y);
    return true;
  }

  private clearRipple(): void {
    if (this.rippleStartTimer >= 0) {
      clearTimeout(this.rippleStartTimer);
    }
    if (this.rippleEndTimer >= 0) {
      clearTimeout(this.rippleEndTimer);
    }
    this.rippleStartTimer = -1;
    this.rippleEndTimer = -1;
    this.rippleVisible = false;
  }

  private showRipple(x: number, y: number): void {
    this.clearRipple();
    this.rippleX = x;
    this.rippleY = y;
    this.rippleScale = 0.5;
    this.rippleOpacity = 0.75;
    this.rippleVisible = true;
    this.rippleStartTimer = setTimeout(() => {
      this.rippleStartTimer = -1;
      animateTo({ duration: 460, curve: Curve.EaseOut }, () => {
        this.rippleScale = 2.0;
        this.rippleOpacity = 0;
      });
    }, 16);
    this.rippleEndTimer = setTimeout(() => {
      this.rippleEndTimer = -1;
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
          this.scheduleDraw();
        })
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const width = Number(newValue.width);
          const height = Number(newValue.height);
          if (width !== this.canvasWidth || height !== this.canvasHeight) {
            this.cancelInput();
            this.canvasWidth = width;
            this.canvasHeight = height;
            this.scheduleDraw();
          }
        })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Cancel || event.touches.length > 1 || !this.canInput()) {
            this.cancelInput();
            return;
          }
          if (event.type === TouchType.Down && event.touches.length === 1) {
            this.cancelInput();
            const point = event.touches[0];
            this.inputPlanId = this.view.plan.id;
            this.inputTemplateId = this.view.plan.templateId;
            this.input.pointerDown(this.view.plan.items, this.viewport(), point.x, point.y);
          }
        })
        .gesture(
          PanGesture({ fingers: 1, distance: 4 })
            .onActionStart((event: GestureEvent) => {
              if (!this.canInput()) {
                this.cancelInput();
                return;
              }
              const itemId = this.input.beginPan();
              if (itemId !== undefined) {
                this.onItemDragStart(itemId);
                this.updatePan(event);
              }
            })
            .onActionUpdate((event: GestureEvent) => {
              this.updatePan(event);
            })
            .onActionEnd((event: GestureEvent) => {
              if (this.updatePan(event) && this.input.endPan()) {
                this.onItemDragEnd();
              }
            })
            .onActionCancel(() => {
              if (this.input.isDragging()) {
                this.cancelInput();
              }
            })
        )
        .onClick((event: ClickEvent) => {
          if (!this.canInput()) {
            return;
          }
          const itemId = this.input.consumeTap();
          if (itemId === undefined) {
            return;
          }
          if (itemId.length > 0) {
            this.onSelect(itemId);
          } else {
            this.onClearSelection();
          }
          this.showRipple(event.x, event.y);
        })
        .onBlur(() => {
          this.cancelInput();
        })
        .onVisibleAreaChange([0], (isVisible: boolean, currentRatio: number) => {
          this.visible = isVisible;
          if (!isVisible) {
            this.cancelInput();
            this.clearRipple();
          }
          this.updateScheduling();
        })
        .id('editor-canvas')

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

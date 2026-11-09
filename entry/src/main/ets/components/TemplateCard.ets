import { SpaceTemplate } from '../model/SpacePlan';
import { AppColors, AppMotion, AppRadius, AppText } from '../theme/Tokens';
import { Viewport } from '../domain/Geometry';
import { SceneRenderer } from '../render/SceneRenderer';
import { SampleLayouts } from './PreviewCanvas';
import { UiIcon } from './UiIcon';

@Component
export struct TemplateCard {
  @Prop template: SpaceTemplate = new SpaceTemplate('dorm', '宿舍', 600, 400, 'template_dorm', '');
  @Prop selected: boolean = false;
  @Prop index: number = 0;
  @Prop @Watch('onActiveChanged') active: boolean = true;
  onChoose: (id: string) => void = () => {};
  @State canvasWidth: number = 0;
  @State canvasHeight: number = 0;
  @State pressed: boolean = false;
  @State appear: number = 0;
  @State appearOffset: number = 18;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private entranceTimer: number = -1;
  private visible: boolean = true;

  aboutToAppear(): void {
    if (!this.active) {
      this.finishEntrance();
      return;
    }
    this.entranceTimer = setTimeout(() => {
      this.entranceTimer = -1;
      animateTo({ duration: AppMotion.slow, curve: Curve.Friction }, () => {
        this.appear = 1;
        this.appearOffset = 0;
      });
    }, this.index * 80 + 40);
  }

  aboutToDisappear(): void {
    this.ready = false;
    this.finishEntrance();
  }

  private finishEntrance(): void {
    if (this.entranceTimer >= 0) {
      clearTimeout(this.entranceTimer);
      this.entranceTimer = -1;
    }
    this.appear = 1;
    this.appearOffset = 0;
    this.pressed = false;
  }

  private onActiveChanged(): void {
    if (!this.active) {
      this.finishEntrance();
    }
    this.draw();
  }

  private draw(): void {
    if (!this.ready || !this.active || !this.visible || this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const viewport = Viewport.fit(this.template, this.canvasWidth, this.canvasHeight, 18);
    SceneRenderer.draw(this.context, SampleLayouts.forTemplate(this.template.id), this.template,
      viewport, '', [], true);
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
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
          .onVisibleAreaChange([0], (isVisible: boolean, currentRatio: number) => {
            this.visible = isVisible;
            this.draw();
          })

        if (this.selected) {
          Stack() {
            Circle()
              .width(30)
              .height(30)
              .fill(AppColors.accent)
            UiIcon({ kind: 'check', iconSize: 17, color: AppColors.white, strokeWidth: 2 })
          }
          .margin({ top: 12, right: 12 })
        }

        Column() {
          Blank()
          Row() {
            Text(`${this.template.width} × ${this.template.height}`)
              .fontSize(AppText.micro)
              .fontColor(AppColors.inkSoft)
              .letterSpacing(0.6)
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor('#F2ECE9')
          .borderRadius(AppRadius.pill)
          .margin({ right: 12, bottom: 12 })
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.End)
        .justifyContent(FlexAlign.End)
      }
      .width('100%')
      .height(158)
      .backgroundColor(AppColors.bgDeep)

      Row() {
        Column() {
          Text(this.template.name)
            .fontSize(AppText.headline)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.ink)
          Text(this.template.caption)
            .fontSize(AppText.small)
            .fontColor(AppColors.inkSoft)
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row({ space: 4 }) {
          Text(this.selected ? '已选择' : '选择')
            .fontSize(AppText.small)
            .fontColor(this.selected ? AppColors.accentDeep : AppColors.inkSoft)
          UiIcon({
            kind: 'forward',
            iconSize: 14,
            color: this.selected ? AppColors.accentDeep : AppColors.inkFaint
          })
        }
        .padding({ left: 10, right: 8, top: 6, bottom: 6 })
        .borderRadius(AppRadius.pill)
        .backgroundColor(this.selected ? AppColors.accentSoft : AppColors.bg)
      }
      .padding({ left: 16, right: 14, top: 14, bottom: 16 })
      .width('100%')
    }
    .width('100%')
    .backgroundColor(AppColors.surface)
    .borderRadius(AppRadius.xl)
    .border({
      width: this.selected ? 2 : 1,
      color: this.selected ? AppColors.accent : AppColors.line
    })
    .clip(true)
    .opacity(this.appear)
    .translate({ y: this.appearOffset })
    .scale({ x: this.pressed ? 0.985 : 1, y: this.pressed ? 0.985 : 1 })
    .animation({ duration: AppMotion.fast, curve: Curve.Friction })
    .shadow({
      radius: this.selected ? 24 : 12,
      color: this.selected ? '#1A5C7F65' : '#0D24261F',
      offsetX: 0,
      offsetY: 8
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.active) {
        this.onChoose(this.template.id);
      }
    })
    .enabled(this.active)
    .id(`template-${this.template.id}`)
  }
}

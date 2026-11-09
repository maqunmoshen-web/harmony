import { PlanSummary } from '../model/SpacePlan';
import { AppColors, AppMotion, AppRadius, AppSpace, AppText } from '../theme/Tokens';
import { Formatter } from '../utils/Format';
import { PlanCard } from '../components/PlanCard';
import { UiIcon } from '../components/UiIcon';

@Component
struct EmptyRoomSketch {
  @Prop @Watch('draw') active: boolean = true;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private draw(): void {
    if (!this.ready || !this.active) {
      return;
    }
    const ctx = this.context;
    ctx.clearRect(0, 0, 150, 104);
    ctx.strokeStyle = AppColors.lineStrong;
    ctx.lineWidth = 1.2;
    ctx.setLineDash([5, 4]);
    ctx.beginPath();
    ctx.moveTo(12, 10);
    ctx.lineTo(138, 10);
    ctx.lineTo(138, 94);
    ctx.lineTo(12, 94);
    ctx.closePath();
    ctx.stroke();
    ctx.setLineDash([]);

    ctx.strokeStyle = AppColors.accent;
    ctx.lineWidth = 1.4;
    ctx.beginPath();
    ctx.moveTo(36, 40);
    ctx.lineTo(72, 40);
    ctx.lineTo(72, 72);
    ctx.lineTo(36, 72);
    ctx.closePath();
    ctx.stroke();

    ctx.fillStyle = AppColors.accentSoft;
    ctx.fillRect(88, 36, 30, 18);
    ctx.strokeStyle = AppColors.lineStrong;
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(88, 60);
    ctx.lineTo(118, 60);
    ctx.stroke();

    ctx.fillStyle = AppColors.bgDeep;
    ctx.beginPath();
    ctx.arc(58, 84, 6, 0, Math.PI * 2);
    ctx.fill();
  }

  build() {
    Canvas(this.context)
      .width(150)
      .height(104)
      .onReady(() => {
        this.ready = true;
        this.draw();
      })
  }
}

@Component
export struct HomeScreen {
  @Prop @Watch('onActiveChanged') active: boolean = true;
  @Prop opening: boolean = false;
  @Prop pageError: string = '';
  @Prop warningMessages: string[] = [];
  @Prop plans: PlanSummary[] = [];
  @Prop loading: boolean = true;
  @Prop warnings: number = 0;
  @Prop storageError: string = '';
  onNew: () => void = () => {};
  onOpen: (id: string) => void = () => {};
  onRetry: () => void = () => {};
  @State entered: number = 0;
  @State appearOffset: number = 12;
  @State ctaPressed: boolean = false;
  private entranceTimer: number = -1;

  aboutToAppear(): void {
    if (!this.active) {
      this.finishEntrance();
      return;
    }
    this.entranceTimer = setTimeout(() => {
      this.entranceTimer = -1;
      animateTo({ duration: 420, curve: Curve.Friction }, () => {
        this.entered = 1;
        this.appearOffset = 0;
      });
    }, 40);
  }

  aboutToDisappear(): void {
    this.finishEntrance();
  }

  private onActiveChanged(): void {
    if (!this.active) {
      this.finishEntrance();
    }
  }

  private finishEntrance(): void {
    if (this.entranceTimer >= 0) {
      clearTimeout(this.entranceTimer);
      this.entranceTimer = -1;
    }
    this.entered = 1;
    this.appearOffset = 0;
    this.ctaPressed = false;
  }

  private latestLabel(): string {
    if (this.plans.length === 0) {
      return '从第一份方案开始';
    }
    return `最近更新 · ${Formatter.relativeTime(this.plans[0].plan.updatedAt)}`;
  }

  @Builder
  primaryAction() {
    Row() {
      UiIcon({ kind: 'plus', iconSize: 18, color: AppColors.surface, strokeWidth: 1.6 })
      Text('新建空间')
        .fontSize(AppText.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.surface)
        .letterSpacing(0.4)
        .margin({ left: 10 })
      Blank()
      Text('→')
        .fontSize(AppText.headline)
        .fontColor(AppColors.surface)
    }
    .width('100%')
    .height(58)
    .padding({ left: 22, right: 20 })
    .backgroundColor(AppColors.ink)
    .borderRadius(AppRadius.lg)
    .scale({ x: this.ctaPressed ? 0.985 : 1, y: this.ctaPressed ? 0.985 : 1 })
    .animation({ duration: AppMotion.fast, curve: Curve.Friction })
    .shadow({ radius: 18, color: '#2424261F', offsetX: 0, offsetY: 8 })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.ctaPressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.ctaPressed = false;
      }
    })
    .onClick(() => {
      if (this.active && !this.opening) {
        this.onNew();
      }
    })
    .enabled(this.active && !this.opening)
    .id('new-space')
  }

  build() {
    Scroll() {
      Column() {
        Row() {
          Stack() {
            UiIcon({ kind: 'logo', iconSize: 22 })
          }
          .width(34)
          .height(34)
          .borderRadius(AppRadius.md)
          .backgroundColor(AppColors.surface)
          .border({ width: 1, color: AppColors.line })

          Text('空间造物局')
            .fontSize(AppText.small)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.ink)
            .letterSpacing(1.4)
            .margin({ left: 10 })

          Blank()

          Text('V 1.0')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
            .letterSpacing(1)
        }
        .width('100%')
        .opacity(this.entered)
        .translate({ y: this.appearOffset })

        Text('把空间，\n变成你想要的样子。')
          .fontSize(AppText.hero)
          .lineHeight(44)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.ink)
          .width('100%')
          .margin({ top: AppSpace.xl })
          .opacity(this.entered)
          .translate({ y: this.appearOffset })

        Text('选择底图，摆放心爱的物件，再把这一版布局好好保存下来。')
          .fontSize(AppText.body)
          .lineHeight(22)
          .fontColor(AppColors.inkSoft)
          .width('100%')
          .margin({ top: AppSpace.sm })
          .opacity(this.entered)
          .translate({ y: this.appearOffset })

        Row({ space: 8 }) {
          Text(`${this.plans.length} 份方案`)
            .fontSize(AppText.small)
            .fontColor(AppColors.inkSoft)
          Text('·')
            .fontSize(AppText.small)
            .fontColor(AppColors.inkFaint)
          Text(this.latestLabel())
            .fontSize(AppText.small)
            .fontColor(AppColors.inkSoft)
        }
        .width('100%')
        .margin({ top: AppSpace.md })
        .opacity(this.entered)
        .translate({ y: this.appearOffset })

        Column() {
          this.primaryAction()
        }
        .margin({ top: AppSpace.lg })
        .opacity(this.entered)
        .translate({ y: this.appearOffset })

        Row() {
          Text('你的方案')
            .fontSize(AppText.headline)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.ink)
          Blank()
          Text(`${this.plans.length}`)
            .fontSize(AppText.small)
            .fontColor(AppColors.inkFaint)
        }
        .width('100%')
        .margin({ top: AppSpace.xl, bottom: AppSpace.md })

        if (this.storageError.length > 0) {
          Column() {
            Text('暂时无法读取本地存储')
              .fontSize(AppText.body)
              .fontColor(AppColors.ink)
            Text(this.storageError)
              .fontSize(AppText.small)
              .fontColor(AppColors.inkSoft)
              .margin({ top: 4 })
            Text('重试')
              .fontSize(AppText.small)
              .fontColor(AppColors.accentDeep)
              .margin({ top: 12 })
              .onClick(() => {
                this.onRetry();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(18)
          .backgroundColor(AppColors.surface)
          .borderRadius(AppRadius.lg)
          .border({ width: 1, color: AppColors.line })
        }

        if (this.pageError.length > 0) {
          Text(this.pageError)
            .id('page-error')
            .fontSize(AppText.small)
            .fontColor(AppColors.danger)
            .width('100%')
            .margin({ bottom: 12 })
        }

        if (this.opening) {
          Text('正在打开方案…')
            .id('plan-opening')
            .fontSize(AppText.small)
            .fontColor(AppColors.inkSoft)
            .width('100%')
            .margin({ bottom: 12 })
        }

        if (this.loading) {
          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Text('')
                .layoutWeight(1)
                .height(76)
                .borderRadius(AppRadius.lg)
                .backgroundColor(AppColors.bgDeep)
              Text('')
                .layoutWeight(1)
                .height(76)
                .borderRadius(AppRadius.lg)
                .backgroundColor(AppColors.bgDeep)
            }
            .width('100%')
            Text('正在读取本地方案…')
              .fontSize(AppText.small)
              .fontColor(AppColors.inkFaint)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        } else if (this.plans.length === 0 && this.storageError.length === 0) {
          Column() {
            EmptyRoomSketch({ active: this.active })
            Text('还没有保存的方案')
              .fontSize(AppText.headline)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.ink)
              .margin({ top: AppSpace.md })
            Text('选一张底图，从空白开始布置。\n保存后会出现在这里。')
              .fontSize(AppText.small)
              .lineHeight(20)
              .fontColor(AppColors.inkSoft)
              .textAlign(TextAlign.Center)
              .margin({ top: AppSpace.xs })
            Text('创建第一份方案')
              .fontSize(AppText.small)
              .fontColor(AppColors.accentDeep)
              .fontWeight(FontWeight.Medium)
              .margin({ top: AppSpace.md })
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(AppRadius.pill)
              .backgroundColor(AppColors.accentSoft)
              .onClick(() => {
                if (this.active && !this.opening) {
                  this.onNew();
                }
              })
              .enabled(this.active && !this.opening)
              .id('new-space-empty')
          }
          .width('100%')
          .padding({ top: 30, bottom: 30, left: 20, right: 20 })
          .backgroundColor(AppColors.surface)
          .borderRadius(AppRadius.xl)
          .border({ width: 1, color: AppColors.line, style: BorderStyle.Dashed })
        } else if (this.plans.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
            ForEach(this.plans, (summary: PlanSummary, index: number) => {
              Column() {
                PlanCard({
                  active: this.active,
                  opening: this.opening,
                  summary: summary,
                  index: index,
                  onOpen: (id: string) => {
                    this.onOpen(id);
                  }
                })
              }
              .width('48.3%')
              .margin({ bottom: 14 })
            }, (summary: PlanSummary) => summary.plan.id)
          }
          .width('100%')
        }

        if (this.warnings > 0) {
          Column({ space: 6 }) {
            ForEach(this.warningMessages, (message: string, index: number) => {
              Text(message)
                .fontSize(AppText.micro)
                .fontColor(AppColors.warning)
                .width('100%')
                .id(`storage-warning-${index}`)
            }, (message: string, index: number) => `${index}-${message}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ top: 4 })
        }

        Blank()

        Column() {
          Text('SPACE STUDIO')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
            .letterSpacing(2.4)
          Text('本地保存 · 离线可用')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
            .margin({ top: 4 })
        }
        .width('100%')
        .margin({ top: AppSpace.xxl, bottom: AppSpace.lg })
      }
      .width('100%')
      .padding({ left: AppSpace.page, right: AppSpace.page, top: AppSpace.lg, bottom: AppSpace.lg })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .backgroundColor(AppColors.bg)
  }
}

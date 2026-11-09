import { PlanSummary, SpacePlan } from '../model/SpacePlan';
import { AppColors, AppMotion, AppRadius, AppText } from '../theme/Tokens';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Formatter } from '../utils/Format';
import { PreviewCanvas } from './PreviewCanvas';

@Component
export struct PlanCard {
  @Prop summary: PlanSummary = new PlanSummary(
    new SpacePlan(1, 'preview', '', 'dorm', [], '', ''), 0, 0);
  @Prop index: number = 0;
  @Prop @Watch('onActiveChanged') active: boolean = true;
  @Prop opening: boolean = false;
  onOpen: (id: string) => void = () => {};
  @State appear: number = 0;
  @State appearOffset: number = 16;
  @State pressed: boolean = false;
  private entranceTimer: number = -1;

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
    }, this.index * AppMotion.stagger);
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
    this.appear = 1;
    this.appearOffset = 0;
    this.pressed = false;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        PreviewCanvas({
          active: this.active,
          plan: this.summary.plan,
          templateId: this.summary.plan.templateId
        })
        Row() {
          Text(`${Formatter.relativeTime(this.summary.plan.updatedAt)}更新`)
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkSoft)
            .backgroundColor('#F2ECE9')
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .borderRadius(AppRadius.pill)
        }
        .margin({ left: 10, bottom: 10 })
        .opacity(0.92)
      }
      .width('100%')
      .height(108)
      .backgroundColor(AppColors.bgDeep)

      Column() {
        Text(this.summary.plan.name.length > 0 ? this.summary.plan.name : '未命名空间')
          .fontSize(AppText.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)

        Row({ space: 5 }) {
          Text(TemplateCatalog.label(this.summary.plan.templateId))
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkSoft)
          Text('·')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
          Text(`${this.summary.plan.items.length} 件`)
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkSoft)
          if (this.summary.conflicts > 0) {
            Row({ space: 3 }) {
              Circle()
                .width(4)
                .height(4)
                .fill(AppColors.warning)
              Text(`${this.summary.conflicts} 处提示`)
                .fontSize(AppText.micro)
                .fontColor(AppColors.warning)
            }
            .margin({ left: 2 })
          }
        }
        .margin({ top: 5 })
        .width('100%')
      }
      .padding({ left: 12, right: 12, top: 11, bottom: 13 })
      .alignItems(HorizontalAlign.Start)
      .width('100%')
    }
    .width('100%')
    .backgroundColor(AppColors.surface)
    .borderRadius(AppRadius.lg)
    .border({ width: 1, color: AppColors.line })
    .clip(true)
    .opacity(this.appear)
    .translate({ y: this.appearOffset })
    .scale({ x: this.pressed ? 0.975 : 1, y: this.pressed ? 0.975 : 1 })
    .animation({ duration: AppMotion.fast, curve: Curve.Friction })
    .shadow({ radius: 16, color: '#0F24261F', offsetX: 0, offsetY: 5 })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.active && !this.opening) {
        this.onOpen(this.summary.plan.id);
      }
    })
    .enabled(this.active && !this.opening)
    .id(`plan-card-${this.summary.plan.id}`)
  }
}

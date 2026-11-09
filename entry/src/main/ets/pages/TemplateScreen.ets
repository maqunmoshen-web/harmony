import { SpaceTemplate } from '../model/SpacePlan';
import { AppColors, AppMotion, AppRadius, AppSpace, AppText } from '../theme/Tokens';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { TemplateCard } from '../components/TemplateCard';
import { UiIcon } from '../components/UiIcon';

@Component
export struct TemplateScreen {
  @Prop @Watch('onActiveChanged') active: boolean = true;
  @Prop pageError: string = '';
  @Prop selectedId: string = '';
  onSelect: (id: string) => void = () => {};
  onBack: () => void = () => {};
  onCreate: () => void = () => {};
  @State entered: number = 0;
  @State appearOffset: number = 14;
  @State pressed: boolean = false;
  private templates: SpaceTemplate[] = TemplateCatalog.list();
  private entranceTimer: number = -1;

  aboutToAppear(): void {
    if (!this.active) {
      this.finishEntrance();
      return;
    }
    this.entranceTimer = setTimeout(() => {
      this.entranceTimer = -1;
      animateTo({ duration: 360, curve: Curve.Friction }, () => {
        this.entered = 1;
        this.appearOffset = 0;
      });
    }, 30);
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
    this.pressed = false;
  }

  private selectedName(): string {
    const template = TemplateCatalog.find(this.selectedId);
    return template === undefined ? '尚未选择' : template.name;
  }

  build() {
    Column() {
      Row() {
        Stack() {
          UiIcon({ kind: 'back', iconSize: 20, color: AppColors.ink })
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor(AppColors.surface)
        .border({ width: 1, color: AppColors.line })
        .onClick(() => {
          this.onBack();
        })

        Blank()

        Text('新建空间')
          .fontSize(AppText.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.ink)
          .letterSpacing(0.6)

        Blank()

        Text('1 / 2')
          .fontSize(AppText.micro)
          .fontColor(AppColors.inkFaint)
          .letterSpacing(1.2)
          .width(40)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .padding({ left: AppSpace.page, right: AppSpace.page, top: AppSpace.sm })
      .opacity(this.entered)
      .translate({ y: this.appearOffset })

      Scroll() {
        Column() {
          Text('先选一张底图。')
            .fontSize(AppText.display)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.ink)
            .width('100%')
            .margin({ top: AppSpace.lg })

          Text('空间尺寸与固定元素会决定布局的边界。\n选好后就可以开始摆放物件。')
            .fontSize(AppText.body)
            .lineHeight(22)
            .fontColor(AppColors.inkSoft)
            .width('100%')
            .margin({ top: AppSpace.xs })

          Column({ space: 14 }) {
            ForEach(this.templates, (template: SpaceTemplate, index: number) => {
              TemplateCard({
                active: this.active,
                template: template,
                selected: this.selectedId === template.id,
                index: index,
                onChoose: (id: string) => {
                  animateTo({ duration: 180, curve: Curve.Friction }, () => {
                    this.onSelect(id);
                  });
                }
              })
            }, (template: SpaceTemplate) => template.id)
          }
          .width('100%')
          .margin({ top: AppSpace.lg })

          Row({ space: 6 }) {
            Circle().width(4).height(4).fill(AppColors.inkFaint)
            Text('底图与门窗为固定示意，不会随物件拖动。')
              .fontSize(AppText.micro)
              .fontColor(AppColors.inkFaint)
          }
          .width('100%')
          .margin({ top: AppSpace.sm })
        }
        .width('100%')
        .padding({ left: AppSpace.page, right: AppSpace.page, bottom: 24 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Column() {
        if (this.pageError.length > 0) {
          Text(this.pageError)
            .id('template-error')
            .fontSize(AppText.small)
            .fontColor(AppColors.danger)
            .width('100%')
            .padding({ left: AppSpace.page, right: AppSpace.page, bottom: 8 })
        }
        Row() {
          Column() {
            Text('当前底图')
              .fontSize(AppText.micro)
              .fontColor(AppColors.inkFaint)
              .letterSpacing(1)
            Text(this.selectedName())
              .fontSize(AppText.body)
              .fontColor(AppColors.ink)
              .margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Row({ space: 8 }) {
            Text('开始布置')
              .fontSize(AppText.body)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.selectedId.length > 0 ? AppColors.surface : AppColors.inkFaint)
              .letterSpacing(0.3)
            UiIcon({
              kind: 'forward',
              iconSize: 16,
              color: this.selectedId.length > 0 ? AppColors.surface : AppColors.inkFaint
            })
          }
          .padding({ left: 20, right: 16, top: 13, bottom: 13 })
          .borderRadius(AppRadius.pill)
          .backgroundColor(this.selectedId.length > 0 ? AppColors.accentDeep : AppColors.bgDeep)
          .scale({ x: this.pressed && this.selectedId.length > 0 ? 0.97 : 1,
            y: this.pressed && this.selectedId.length > 0 ? 0.97 : 1 })
          .animation({ duration: AppMotion.fast, curve: Curve.Friction })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.pressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.pressed = false;
            }
          })
          .onClick(() => {
            if (this.active && this.selectedId.length > 0) {
              this.onCreate();
            }
          })
          .enabled(this.active && this.selectedId.length > 0)
          .id('template-create')
        }
        .width('100%')
        .padding({ left: AppSpace.page, right: AppSpace.page, top: 12, bottom: 8 })
      }
      .width('100%')
      .backgroundColor(AppColors.bg)
      .border({ width: 1, color: AppColors.line })
      .borderRadius({ topLeft: 0, topRight: 0 })
      .padding({ bottom: 8 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bg)
  }
}

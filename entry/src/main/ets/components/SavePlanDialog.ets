import { AppColors, AppMotion, AppRadius, AppSpace, AppText } from '../theme/Tokens';
import { Validation } from '../model/Validation';
import { UiIcon } from './UiIcon';

@Component
export struct SavePlanDialog {
  @Prop @Watch('onActiveChanged') active: boolean = true;
  @Prop initialName: string = '';
  @Prop busy: boolean = false;
  @Prop errorMessage: string = '';
  onCancel: () => void = () => {};
  onConfirm: (name: string) => void = () => {};
  onNameChange: (name: string) => void = () => {};
  @State name: string = '';
  @State entered: boolean = false;
  @State touched: boolean = false;
  @State confirmPressed: boolean = false;
  private entranceTimer: number = -1;

  aboutToAppear(): void {
    this.name = this.initialName;
    if (!this.active) {
      this.finishEntrance();
      return;
    }
    this.entranceTimer = setTimeout(() => {
      this.entranceTimer = -1;
      animateTo({ duration: AppMotion.base, curve: Curve.Friction }, () => {
        this.entered = true;
      });
    }, 20);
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
    this.entered = true;
    this.confirmPressed = false;
  }

  private trimmedLength(): number {
    return Validation.codePointLength(Validation.normalizeName(this.name));
  }

  private isValid(): boolean {
    return Validation.isValidName(this.name);
  }

  private hint(): string {
    if (this.errorMessage.length > 0) {
      return this.errorMessage;
    }
    if (this.touched && !this.isValid()) {
      return '名称需为 1～30 个字符';
    }
    return '名称会显示在方案列表中，之后仍可修改。';
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(AppColors.scrim)
        .onClick(() => {
          if (!this.busy) {
            this.onCancel();
          }
        })

      Column() {
        Column()
          .width(38)
          .height(4)
          .borderRadius(2)
          .backgroundColor(AppColors.lineStrong)

        Row() {
          Column() {
            Text('保存方案')
              .fontSize(AppText.title)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.ink)
            Text('为这一版布局取个名字')
              .fontSize(AppText.small)
              .fontColor(AppColors.inkSoft)
              .margin({ top: 4 })
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Stack() {
            UiIcon({ kind: 'close', iconSize: 18, color: AppColors.inkSoft })
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(AppColors.bg)
          .onClick(() => {
            if (!this.busy) {
              this.onCancel();
            }
          })
        }
        .width('100%')
        .margin({ top: AppSpace.lg })

        TextInput({ text: this.name, placeholder: '例如：周末阅读角' })
          .id('plan-name-input')
          .height(54)
          .width('100%')
          .fontSize(16)
          .fontColor(AppColors.ink)
          .placeholderColor(AppColors.inkFaint)
          .placeholderFont({ size: 15 })
          .backgroundColor(AppColors.bg)
          .borderRadius(AppRadius.md)
          .padding({ left: 16, right: 16 })
          .margin({ top: AppSpace.lg })
          .enabled(!this.busy)
          .onChange((value: string) => {
            this.name = value;
            this.touched = true;
            this.onNameChange(value);
          })

        Row() {
          Text(this.hint())
            .id('save-validation')
            .fontSize(AppText.micro)
            .fontColor(this.errorMessage.length > 0 || (this.touched && !this.isValid())
              ? AppColors.danger : AppColors.inkFaint)
            .layoutWeight(1)
            .maxLines(2)
          Text(`${this.trimmedLength()} / 30`)
            .fontSize(AppText.micro)
            .fontColor(this.trimmedLength() > 30 ? AppColors.danger : AppColors.inkFaint)
        }
        .width('100%')
        .margin({ top: 8 })

        Row({ space: 10 }) {
          Text('取消')
            .fontSize(AppText.body)
            .fontColor(AppColors.inkSoft)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(50)
            .borderRadius(AppRadius.md)
            .backgroundColor(AppColors.bg)
            .onClick(() => {
              if (!this.busy) {
                this.onCancel();
              }
            })

          Row({ space: 6 }) {
            if (this.busy) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(0xFFFFFFFF)
            }
            Text(this.busy ? '保存中…' : '保存')
              .fontSize(AppText.body)
              .fontWeight(FontWeight.Medium)
              .fontColor(AppColors.surface)
          }
          .layoutWeight(1)
          .height(50)
          .justifyContent(FlexAlign.Center)
          .borderRadius(AppRadius.md)
          .backgroundColor(this.isValid() && !this.busy ? AppColors.accentDeep : '#9DA79A')
          .scale({ x: this.confirmPressed && this.isValid() ? 0.98 : 1,
            y: this.confirmPressed && this.isValid() ? 0.98 : 1 })
          .animation({ duration: AppMotion.fast, curve: Curve.Friction })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.confirmPressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.confirmPressed = false;
            }
          })
          .onClick(() => {
            if (this.isValid() && !this.busy) {
              this.onConfirm(this.name);
            } else {
              this.touched = true;
            }
          })
          .enabled(this.isValid() && !this.busy)
          .id('save-confirm')
        }
        .width('100%')
        .margin({ top: AppSpace.lg })
      }
      .width('100%')
      .padding({ left: AppSpace.page, right: AppSpace.page, top: 10, bottom: 30 })
      .backgroundColor(AppColors.surface)
      .borderRadius({ topLeft: AppRadius.xl, topRight: AppRadius.xl })
      .translate({ y: this.entered ? 0 : 48 })
      .opacity(this.entered ? 1 : 0)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
  }
}

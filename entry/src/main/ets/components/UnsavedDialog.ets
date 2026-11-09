import { AppColors, AppMotion, AppRadius, AppSpace, AppText } from '../theme/Tokens';

@Component
export struct UnsavedDialog {
  onContinue: () => void = () => {};
  onDiscard: () => void = () => {};
  onSave: () => void = () => {};
  @State entered: boolean = false;

  aboutToAppear(): void {
    setTimeout(() => {
      animateTo({ duration: AppMotion.base, curve: Curve.Friction }, () => {
        this.entered = true;
      });
    }, 16);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(AppColors.scrim)
        .onClick(() => {
          this.onContinue();
        })

      Column() {
        Text('要离开编辑吗？')
          .fontSize(AppText.title)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.ink)
          .width('100%')
        Text('当前布局还有未保存的修改。保存后再离开，或者放弃这一次的调整。')
          .fontSize(AppText.small)
          .lineHeight(21)
          .fontColor(AppColors.inkSoft)
          .margin({ top: 10 })
          .width('100%')

        Column({ space: 8 }) {
          Text('保存后退出')
            .fontSize(AppText.body)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.surface)
            .textAlign(TextAlign.Center)
            .width('100%')
            .height(48)
            .borderRadius(AppRadius.md)
            .backgroundColor(AppColors.accentDeep)
            .onClick(() => {
              this.onSave();
            })

          Text('放弃修改')
            .fontSize(AppText.body)
            .fontColor(AppColors.danger)
            .textAlign(TextAlign.Center)
            .width('100%')
            .height(46)
            .borderRadius(AppRadius.md)
            .backgroundColor(AppColors.dangerSoft)
            .onClick(() => {
              this.onDiscard();
            })

          Text('继续编辑')
            .fontSize(AppText.body)
            .fontColor(AppColors.inkSoft)
            .textAlign(TextAlign.Center)
            .width('100%')
            .height(46)
            .onClick(() => {
              this.onContinue();
            })
        }
        .width('100%')
        .margin({ top: AppSpace.lg })
      }
      .width('86%')
      .padding({ left: 22, right: 22, top: 24, bottom: 14 })
      .backgroundColor(AppColors.surface)
      .borderRadius(AppRadius.xl)
      .shadow({ radius: 32, color: '#3324261F', offsetX: 0, offsetY: 14 })
      .scale({ x: this.entered ? 1 : 0.94, y: this.entered ? 1 : 0.94 })
      .opacity(this.entered ? 1 : 0)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
  }
}

import { AppColors, AppMotion, AppRadius, AppText } from '../theme/Tokens';
import { UiIcon } from './UiIcon';

@Component
export struct ToastBar {
  @Prop message: string = '';
  @Prop kind: string = 'success';
  @State entered: boolean = false;

  aboutToAppear(): void {
    setTimeout(() => {
      animateTo({ duration: AppMotion.base, curve: Curve.Friction }, () => {
        this.entered = true;
      });
    }, 16);
  }

  build() {
    Row({ space: 8 }) {
      if (this.kind === 'success') {
        UiIcon({ kind: 'check', iconSize: 15, color: AppColors.surface, strokeWidth: 2 })
      } else {
        UiIcon({ kind: 'close', iconSize: 14, color: AppColors.surface, strokeWidth: 2 })
      }
      Text(this.message)
        .fontSize(AppText.small)
        .fontColor(AppColors.surface)
        .maxLines(2)
    }
    .padding({ left: 16, right: 18, top: 11, bottom: 11 })
    .backgroundColor(this.kind === 'success' ? AppColors.ink : AppColors.danger)
    .borderRadius(AppRadius.pill)
    .shadow({ radius: 20, color: '#3324261F', offsetX: 0, offsetY: 8 })
    .opacity(this.entered ? 1 : 0)
    .translate({ y: this.entered ? 0 : 12 })
  }
}

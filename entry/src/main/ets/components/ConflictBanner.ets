import { AppColors, AppRadius, AppText } from '../theme/Tokens';

@Component
export struct ConflictBanner {
  @Prop outOfBounds: number = 0;
  @Prop overlaps: number = 0;

  build() {
    Row({ space: 8 }) {
      Stack() {
        Circle()
          .width(16)
          .height(16)
          .fill(AppColors.warning)
        Text('!')
          .fontSize(10)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.white)
      }

      Text(this.outOfBounds > 0 && this.overlaps > 0
        ? `${this.outOfBounds} 处越界 · ${this.overlaps} 对重叠`
        : (this.outOfBounds > 0 ? `${this.outOfBounds} 处越界` : `${this.overlaps} 对重叠`))
        .fontSize(AppText.small)
        .fontColor(AppColors.warning)
        .fontWeight(FontWeight.Medium)

      Text('仍可保存')
        .fontSize(AppText.micro)
        .fontColor(AppColors.warning)
        .opacity(0.75)
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .backgroundColor(AppColors.warningSoft)
    .borderRadius(AppRadius.pill)
    .border({ width: 1, color: '#EBD3C2' })
    .hitTestBehavior(HitTestMode.None)
    .id('conflict-summary')
  }
}

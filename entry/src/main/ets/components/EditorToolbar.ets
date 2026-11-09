import { AppColors, AppMotion, AppRadius, AppText } from '../theme/Tokens';
import { UiIcon } from './UiIcon';
import { SpaceConstants } from '../model/SpacePlan';

@Component
struct ToolButton {
  @Prop kind: string = 'plus';
  @Prop interactive: boolean = true;
  @Prop danger: boolean = false;
  onTap: () => void = () => {};
  @State pressed: boolean = false;

  build() {
    Stack() {
      UiIcon({
        kind: this.kind,
        iconSize: 19,
        color: !this.interactive ? AppColors.inkFaint : (this.danger ? AppColors.danger : AppColors.ink),
        strokeWidth: 1.7
      })
    }
    .width(38)
    .height(38)
    .borderRadius(19)
    .backgroundColor(this.pressed && this.interactive ? AppColors.bgDeep : AppColors.transparent)
    .opacity(this.interactive ? 1 : 0.4)
    .scale({ x: this.pressed && this.interactive ? 0.94 : 1,
      y: this.pressed && this.interactive ? 0.94 : 1 })
    .animation({ duration: AppMotion.fast, curve: Curve.Friction })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.interactive) {
        this.onTap();
      }
    })
    .enabled(this.interactive)
  }
}

@Component
export struct EditorToolbar {
  @Prop zoom: number = 1.0;
  @Prop interactive: boolean = true;
  onScaleOut: () => void = () => {};
  onScaleIn: () => void = () => {};
  onRotate: () => void = () => {};
  onDelete: () => void = () => {};

  build() {
    Row() {
      ToolButton({
        kind: 'minus',
        interactive: this.interactive && this.zoom > SpaceConstants.SCALE_MIN,
        onTap: () => {
          this.onScaleOut();
        }
      })
      .id('action-scale-down')

      Text(`${Math.round(this.zoom * 100)}%`)
        .fontSize(AppText.small)
        .fontColor(AppColors.ink)
        .width(46)
        .textAlign(TextAlign.Center)
        .letterSpacing(0.4)

      ToolButton({
        kind: 'plus',
        interactive: this.interactive && this.zoom < SpaceConstants.SCALE_MAX,
        onTap: () => {
          this.onScaleIn();
        }
      })
      .id('action-scale-up')

      Divider()
        .vertical(true)
        .height(20)
        .color(AppColors.line)
        .margin({ left: 4, right: 4 })

      ToolButton({
        kind: 'rotate',
        interactive: this.interactive,
        onTap: () => {
          this.onRotate();
        }
      })
      .id('action-rotate')

      Divider()
        .vertical(true)
        .height(20)
        .color(AppColors.line)
        .margin({ left: 4, right: 4 })

      ToolButton({
        kind: 'trash',
        interactive: this.interactive,
        danger: true,
        onTap: () => {
          this.onDelete();
        }
      })
      .id('action-delete')
    }
    .padding({ left: 5, right: 5, top: 4, bottom: 4 })
    .backgroundColor(AppColors.surfaceRaised)
    .borderRadius(AppRadius.pill)
    .border({ width: 1, color: AppColors.line })
    .shadow({ radius: 20, color: '#1A24261F', offsetX: 0, offsetY: 8 })
  }
}

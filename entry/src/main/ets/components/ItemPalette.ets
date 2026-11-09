import { ItemType } from '../model/SpacePlan';
import { AppColors, AppRadius, AppText } from '../theme/Tokens';
import { ItemGlyph } from '../render/ItemGlyph';
import { ItemCatalog } from '../catalog/ItemCatalog';

@Component
struct PaletteChip {
  @Prop type: ItemType = new ItemType('bed', '床', 120, 200, 'item_bed', '#DCCBAB');
  @Prop @Watch('onInteractiveChanged') interactive: boolean = true;
  onAdd: (typeId: string) => void = () => {};
  @State pressed: boolean = false;
  @State pop: boolean = false;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private popTimer: number = -1;

  aboutToDisappear(): void {
    this.clearPop();
  }

  private onInteractiveChanged(): void {
    if (!this.interactive) {
      this.clearPop();
    }
  }

  private clearPop(): void {
    if (this.popTimer >= 0) {
      clearTimeout(this.popTimer);
      this.popTimer = -1;
    }
    this.pop = false;
    this.pressed = false;
  }

  private drawGlyph(): void {
    const ctx = this.context;
    ctx.clearRect(0, 0, 40, 40);
    const fit = Math.min(30 / this.type.baseWidth, 30 / this.type.baseHeight);
    ctx.save();
    ctx.translate(20, 20);
    ctx.scale(fit, fit);
    ItemGlyph.draw(ctx, this.type.id, this.type.baseWidth, this.type.baseHeight, 1);
    ctx.restore();
  }

  build() {
    Column() {
      Canvas(this.context)
        .width(40)
        .height(40)
        .onReady(() => {
          this.drawGlyph();
        })
      Text(this.type.name)
        .fontSize(AppText.micro)
        .fontColor(AppColors.inkSoft)
        .margin({ top: 2 })
    }
    .width(66)
    .padding({ top: 9, bottom: 8 })
    .backgroundColor(AppColors.surface)
    .borderRadius(AppRadius.md)
    .border({ width: 1, color: AppColors.line })
    .opacity(this.interactive ? 1 : 0.45)
    .scale({ x: this.pop ? 1.06 : (this.pressed ? 0.94 : 1),
      y: this.pop ? 1.06 : (this.pressed ? 0.94 : 1) })
    .animation({ duration: 170, curve: Curve.Friction })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (!this.interactive) {
        return;
      }
      this.onAdd(this.type.id);
      this.pop = true;
      if (this.popTimer >= 0) {
        clearTimeout(this.popTimer);
      }
      this.popTimer = setTimeout(() => {
        this.popTimer = -1;
        this.pop = false;
      }, 120);
    })
    .enabled(this.interactive)
    .id(`item-type-${this.type.id}`)
  }
}

@Component
export struct ItemPalette {
  @Prop interactive: boolean = true;
  onAdd: (typeId: string) => void = () => {};
  private items: ItemType[] = ItemCatalog.list();

  build() {
    Column() {
      Row() {
        Text('物件库')
          .fontSize(AppText.micro)
          .fontColor(AppColors.inkFaint)
          .letterSpacing(1.2)
        Blank()
        Text('点击添加，自动选中')
          .fontSize(AppText.micro)
          .fontColor(AppColors.inkFaint)
      }
      .width('100%')
      .padding({ left: 4, right: 4 })
      .margin({ bottom: 8 })

      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.items, (type: ItemType) => {
            PaletteChip({
              type: type,
              interactive: this.interactive,
              onAdd: (typeId: string) => {
                this.onAdd(typeId);
              }
            })
          }, (type: ItemType) => type.id)
        }
        .padding({ left: 2, right: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
    }
    .width('100%')
  }
}

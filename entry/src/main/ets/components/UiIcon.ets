import { AppColors } from '../theme/Tokens';

class IconPainter {
  static polyline(ctx: CanvasRenderingContext2D, points: number[]): void {
    if (points.length < 4) {
      return;
    }
    ctx.beginPath();
    ctx.moveTo(points[0], points[1]);
    for (let i = 2; i < points.length; i += 2) {
      ctx.lineTo(points[i], points[i + 1]);
    }
    ctx.stroke();
  }

  static undoArrow(ctx: CanvasRenderingContext2D, mirrored: boolean): void {
    ctx.save();
    if (mirrored) {
      ctx.translate(24, 0);
      ctx.scale(-1, 1);
    }
    ctx.beginPath();
    ctx.moveTo(8.5, 7.5);
    ctx.lineTo(4, 12);
    ctx.lineTo(8.5, 16.5);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(4.5, 12);
    ctx.lineTo(14, 12);
    ctx.arc(14, 15, 3, -Math.PI / 2, Math.PI / 2);
    ctx.stroke();
    ctx.restore();
  }

  static logo(ctx: CanvasRenderingContext2D): void {
    ctx.strokeStyle = AppColors.ink;
    ctx.beginPath();
    ctx.moveTo(4, 5.5);
    ctx.lineTo(20, 5.5);
    ctx.lineTo(20, 18.5);
    ctx.lineTo(4, 18.5);
    ctx.closePath();
    ctx.stroke();
    ctx.fillStyle = AppColors.accent;
    ctx.fillRect(7, 8.5, 5.5, 4);
    ctx.fillStyle = AppColors.ink;
    ctx.fillRect(14.5, 8.5, 3, 7);
    ctx.strokeStyle = AppColors.ink;
    ctx.beginPath();
    ctx.moveTo(7, 15.5);
    ctx.lineTo(12.5, 15.5);
    ctx.stroke();
  }
}

@Component
export struct UiIcon {
  @Prop @Watch('redraw') kind: string = 'back';
  @Prop @Watch('redraw') iconSize: number = 20;
  @Prop @Watch('redraw') color: string = AppColors.ink;
  @Prop @Watch('redraw') strokeWidth: number = 1.7;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;

  private redraw(): void {
    if (!this.ready) {
      return;
    }
    const ctx = this.context;
    const size = this.iconSize;
    const unit = size / 24;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, size, size);
    ctx.scale(unit, unit);
    ctx.strokeStyle = this.color;
    ctx.fillStyle = this.color;
    ctx.lineWidth = this.strokeWidth;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    const kind = this.kind;
    if (kind === 'back') {
      IconPainter.polyline(ctx, [15, 5, 8, 12, 15, 19]);
    } else if (kind === 'forward') {
      IconPainter.polyline(ctx, [9, 5, 16, 12, 9, 19]);
    } else if (kind === 'plus') {
      IconPainter.polyline(ctx, [12, 5, 12, 19]);
      IconPainter.polyline(ctx, [5, 12, 19, 12]);
    } else if (kind === 'minus') {
      IconPainter.polyline(ctx, [5, 12, 19, 12]);
    } else if (kind === 'check') {
      IconPainter.polyline(ctx, [5, 12.5, 10, 17.5, 19, 6.5]);
    } else if (kind === 'close') {
      IconPainter.polyline(ctx, [6, 6, 18, 18]);
      IconPainter.polyline(ctx, [18, 6, 6, 18]);
    } else if (kind === 'save') {
      IconPainter.polyline(ctx, [12, 4, 12, 15]);
      IconPainter.polyline(ctx, [7, 10, 12, 15, 17, 10]);
      IconPainter.polyline(ctx, [5, 20, 19, 20]);
    } else if (kind === 'trash') {
      IconPainter.polyline(ctx, [5, 7, 19, 7]);
      IconPainter.polyline(ctx, [10, 7, 10, 4.5, 14, 4.5, 14, 7]);
      IconPainter.polyline(ctx, [7.5, 7, 8.5, 20, 15.5, 20, 16.5, 7]);
      IconPainter.polyline(ctx, [11, 11, 11, 16.5]);
      IconPainter.polyline(ctx, [13, 11, 13, 16.5]);
    } else if (kind === 'undo') {
      IconPainter.undoArrow(ctx, false);
    } else if (kind === 'redo') {
      IconPainter.undoArrow(ctx, true);
    } else if (kind === 'rotate') {
      ctx.beginPath();
      ctx.arc(12, 12.5, 6.4, -Math.PI * 0.85, Math.PI * 0.62);
      ctx.stroke();
      IconPainter.polyline(ctx, [15.6, 4.4, 17.5, 8.9, 12.9, 8.8]);
    } else if (kind === 'logo') {
      IconPainter.logo(ctx);
    } else if (kind === 'sparkle') {
      IconPainter.polyline(ctx, [12, 3, 13.6, 9.4, 20, 11, 13.6, 12.6, 12, 19, 10.4, 12.6, 4, 11, 10.4, 9.4, 12, 3]);
    } else if (kind === 'grid') {
      IconPainter.polyline(ctx, [4, 4, 20, 4, 20, 20, 4, 20, 4, 4]);
      IconPainter.polyline(ctx, [12, 4, 12, 20]);
      IconPainter.polyline(ctx, [4, 12, 20, 12]);
    }
  }

  build() {
    Canvas(this.context)
      .width(this.iconSize)
      .height(this.iconSize)
      .onReady(() => {
        this.ready = true;
        this.redraw();
      })
      .accessibilityText(this.kind)
  }
}

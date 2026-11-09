import { ConflictKind, EditorViewState, PlacedItem } from '../model/SpacePlan';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { ItemCatalog } from '../catalog/ItemCatalog';
import { AppColors, AppMotion, AppRadius, AppSpace, AppText } from '../theme/Tokens';
import { LayoutCanvas } from '../components/LayoutCanvas';
import { ItemPalette } from '../components/ItemPalette';
import { EditorToolbar } from '../components/EditorToolbar';
import { ConflictBanner } from '../components/ConflictBanner';
import { SavePlanDialog } from '../components/SavePlanDialog';
import { UnsavedDialog } from '../components/UnsavedDialog';
import { ToastBar } from '../components/Toast';
import { UiIcon } from '../components/UiIcon';

@Component
struct CanvasIconButton {
  @Prop kind: string = 'undo';
  @Prop active: boolean = false;
  onTap: () => void = () => {};
  @State pressed: boolean = false;

  build() {
    Stack() {
      UiIcon({
        kind: this.kind,
        iconSize: 18,
        color: this.active ? AppColors.ink : AppColors.inkFaint,
        strokeWidth: 1.7
      })
    }
    .width(34)
    .height(34)
    .borderRadius(17)
    .opacity(this.active ? 1 : 0.38)
    .backgroundColor(this.pressed && this.active ? AppColors.bgDeep : AppColors.transparent)
    .scale({ x: this.pressed && this.active ? 0.93 : 1,
      y: this.pressed && this.active ? 0.93 : 1 })
    .animation({ duration: AppMotion.fast, curve: Curve.Friction })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      if (this.active) {
        this.onTap();
      }
    })
    .enabled(this.active)
  }
}

@Component
export struct EditorScreen {
  @Prop view: EditorViewState = EditorViewState.empty();
  @Prop active: boolean = true;
  @Prop saveVisible: boolean = false;
  @Prop saveBusy: boolean = false;
  @Prop saveError: string = '';
  @Prop saveInitialName: string = '';
  @Prop unsavedVisible: boolean = false;
  @Prop toastMessage: string = '';
  @Prop toastKind: string = 'success';
  onBack: () => void = () => {};
  onOpenSave: () => void = () => {};
  onUndo: () => void = () => {};
  onRedo: () => void = () => {};
  onAdd: (typeId: string) => void = () => {};
  onSelect: (id: string) => void = () => {};
  onClearSelection: () => void = () => {};
  onItemDragStart: (id: string) => void = () => {};
  onItemDragUpdate: (deltaX: number, deltaY: number) => void = () => {};
  onItemDragEnd: () => void = () => {};
  onItemDragCancel: () => void = () => {};
  onScaleOut: () => void = () => {};
  onScaleIn: () => void = () => {};
  onRotate: () => void = () => {};
  onDelete: () => void = () => {};
  onCancelSave: () => void = () => {};
  onConfirmSave: (name: string) => void = () => {};
  onSaveNameChange: (name: string) => void = () => {};
  onContinueEditing: () => void = () => {};
  onDiscard: () => void = () => {};
  onSaveAndExit: () => void = () => {};

  private canEdit(): boolean {
    return this.active && !this.view.isSaving && !this.view.isDragging &&
      !this.saveVisible && !this.unsavedVisible;
  }

  private selectedItem(): PlacedItem | undefined {
    for (let i = 0; i < this.view.plan.items.length; i++) {
      if (this.view.plan.items[i].id === this.view.selectedItemId) {
        return this.view.plan.items[i];
      }
    }
    return undefined;
  }

  private outOfBoundsCount(): number {
    let count = 0;
    for (let i = 0; i < this.view.conflicts.length; i++) {
      if (this.view.conflicts[i].kind === ConflictKind.OUT_OF_BOUNDS) {
        count += 1;
      }
    }
    return count;
  }

  private overlapCount(): number {
    let count = 0;
    for (let i = 0; i < this.view.conflicts.length; i++) {
      if (this.view.conflicts[i].kind === ConflictKind.OVERLAP) {
        count += 1;
      }
    }
    return count;
  }

  private title(): string {
    return this.view.plan.name.length > 0 ? this.view.plan.name : '未命名空间';
  }

  @Builder
  header() {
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

      Column() {
        Text(this.title())
          .fontSize(AppText.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 5 }) {
          Text(TemplateCatalog.label(this.view.plan.templateId))
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
          Text('·')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
          Text(`${this.view.plan.items.length} 件`)
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
          if (this.view.isDirty) {
            Row({ space: 3 }) {
              Circle()
                .width(4)
                .height(4)
                .fill(AppColors.warning)
              Text('未保存')
                .fontSize(AppText.micro)
                .fontColor(AppColors.warning)
            }
            .margin({ left: 4 })
          }
        }
        .margin({ top: 3 })
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12 })

      Row({ space: 6 }) {
        UiIcon({
          kind: 'save',
          iconSize: 16,
          color: AppColors.surface,
          strokeWidth: 1.6
        })
        Text(this.view.isSaving ? '保存中' : '保存')
          .fontSize(AppText.small)
          .fontWeight(FontWeight.Medium)
          .fontColor(AppColors.surface)
      }
      .height(38)
      .padding({ left: 16, right: 16 })
      .borderRadius(AppRadius.pill)
      .backgroundColor(AppColors.ink)
      .opacity(this.canEdit() ? 1 : 0.55)
      .onClick(() => {
        if (this.canEdit()) {
          this.onOpenSave();
        }
      })
      .enabled(this.canEdit())
      .id('action-save')
    }
    .width('100%')
    .padding({ left: AppSpace.page, right: AppSpace.page, top: 6, bottom: 10 })
  }

  @Builder
  canvasArea() {
    Stack({ alignContent: Alignment.Top }) {
      LayoutCanvas({
        view: this.view,
        active: this.active,
        interactive: this.active && !this.view.isSaving && !this.saveVisible && !this.unsavedVisible,
        onSelect: (id: string) => {
          this.onSelect(id);
        },
        onClearSelection: () => {
          this.onClearSelection();
        },
        onItemDragStart: (id: string) => {
          this.onItemDragStart(id);
        },
        onItemDragUpdate: (deltaX: number, deltaY: number) => {
          this.onItemDragUpdate(deltaX, deltaY);
        },
        onItemDragEnd: () => {
          this.onItemDragEnd();
        },
        onItemDragCancel: () => {
          this.onItemDragCancel();
        }
      })

      if (this.view.plan.items.length === 0) {
        Column() {
          Text('画布是空的')
            .fontSize(AppText.body)
            .fontColor(AppColors.inkSoft)
          Text('从下方物件库添加第一件家具')
            .fontSize(AppText.small)
            .fontColor(AppColors.inkFaint)
            .margin({ top: 5 })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }

      Row() {
        if (this.outOfBoundsCount() > 0 || this.overlapCount() > 0) {
          ConflictBanner({
            outOfBounds: this.outOfBoundsCount(),
            overlaps: this.overlapCount()
          })
        }
        Blank()
        Row() {
          CanvasIconButton({
            kind: 'undo',
            active: this.view.canUndo && this.canEdit(),
            onTap: () => {
              this.onUndo();
            }
          })
          .id('action-undo')
          Divider()
            .vertical(true)
            .height(16)
            .color(AppColors.line)
          CanvasIconButton({
            kind: 'redo',
            active: this.view.canRedo && this.canEdit(),
            onTap: () => {
              this.onRedo();
            }
          })
          .id('action-redo')
        }
        .padding({ left: 3, right: 3, top: 2, bottom: 2 })
        .backgroundColor('#FBFAF6')
        .borderRadius(AppRadius.pill)
        .border({ width: 1, color: AppColors.line })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12 })
    }
    .width('100%')
    .layoutWeight(1)
    .backgroundColor(AppColors.surface)
    .borderRadius(AppRadius.xl)
    .border({ width: 1, color: AppColors.line })
    .clip(true)
  }

  @Builder
  selectionHint() {
    Row() {
      if (this.selectedItem() !== undefined) {
        Circle()
          .width(5)
          .height(5)
          .fill(AppColors.accent)
        Text(this.selectedProperties())
          .fontSize(AppText.micro)
          .fontColor(AppColors.inkSoft)
          .margin({ left: 6 })
          .layoutWeight(1)
          .maxLines(2)
          .id('selected-item-properties')
      } else {
        Text('点击物件选中，拖动调整位置')
          .fontSize(AppText.micro)
          .fontColor(AppColors.inkFaint)
      }
      Blank()
    }
    .width('100%')
    .height(34)
    .padding({ left: 6, right: 6 })
  }

  private selectedProperties(): string {
    const item = this.selectedItem();
    if (item === undefined) {
      return '';
    }
    const x = Math.round(item.x * 10) / 10;
    const y = Math.round(item.y * 10) / 10;
    return `${ItemCatalog.label(item.typeId)} · 位置 ${x}, ${y} · ${Math.round(item.scale * 100)}% · ${item.rotation}°`;
  }

  @Builder
  bottomPanel() {
    Column() {
      if (this.selectedItem() !== undefined) {
        Row() {
          EditorToolbar({
            zoom: this.selectedItem()?.scale ?? 1,
            interactive: this.canEdit(),
            onScaleOut: () => {
              this.onScaleOut();
            },
            onScaleIn: () => {
              this.onScaleIn();
            },
            onRotate: () => {
              this.onRotate();
            },
            onDelete: () => {
              this.onDelete();
            }
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .margin({ bottom: 10 })
      } else {
        Row() {
          Text('选择一个物件，调整尺寸与角度')
            .fontSize(AppText.micro)
            .fontColor(AppColors.inkFaint)
        }
        .height(52)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(AppColors.surface)
        .borderRadius(AppRadius.pill)
        .border({ width: 1, color: AppColors.line })
        .margin({ bottom: 10 })
      }

      ItemPalette({
        interactive: this.canEdit(),
        onAdd: (typeId: string) => {
          this.onAdd(typeId);
        }
      })
    }
    .width('100%')
    .padding({ left: AppSpace.page, right: AppSpace.page, bottom: 10 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        this.header()
        Column() {
          this.canvasArea()
          this.selectionHint()
        }
        .layoutWeight(1)
        .padding({ left: 16, right: 16 })

        this.bottomPanel()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppColors.bg)

      if (this.toastMessage.length > 0) {
        Row() {
          ToastBar({ active: this.active, message: this.toastMessage, kind: this.toastKind })
        }
        .margin({ bottom: 196 })
        .hitTestBehavior(HitTestMode.None)
      }

      if (this.saveVisible) {
        SavePlanDialog({
          active: this.active,
          initialName: this.saveInitialName,
          busy: this.saveBusy,
          errorMessage: this.saveError,
          onCancel: () => {
            this.onCancelSave();
          },
          onConfirm: (name: string) => {
            this.onConfirmSave(name);
          },
          onNameChange: (name: string) => {
            this.onSaveNameChange(name);
          }
        })
      }

      if (this.unsavedVisible) {
        UnsavedDialog({
          active: this.active,
          onContinue: () => {
            this.onContinueEditing();
          },
          onDiscard: () => {
            this.onDiscard();
          },
          onSave: () => {
            this.onSaveAndExit();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

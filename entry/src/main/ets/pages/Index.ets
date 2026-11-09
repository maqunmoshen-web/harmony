import { EditorViewState, PlanSummary, SpacePlan } from '../model/SpacePlan';
import { OperationResult } from '../model/Errors';
import { EditorEngine } from '../domain/EditorEngine';
import { PlanRepository } from '../repository/PlanRepository';
import { FilePlanStore } from '../platform/FileStore';
import { Clock, IdSource, SystemClock, SystemIdSource } from '../platform/Ids';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { AppColors, AppMotion } from '../theme/Tokens';
import { Formatter } from '../utils/Format';
import { HomeScreen } from './HomeScreen';
import { TemplateScreen } from './TemplateScreen';
import { EditorScreen } from './EditorScreen';

@Entry
@Component
struct Index {
  @State screen: string = 'home';
  @State screenOpacity: number = 1;
  @State screenShift: number = 0;
  @State plans: PlanSummary[] = [];
  @State loading: boolean = true;
  @State warnings: number = 0;
  @State storageError: string = '';
  @State selectedTemplateId: string = '';
  @State editorView: EditorViewState = EditorViewState.empty();
  @State saveVisible: boolean = false;
  @State saveBusy: boolean = false;
  @State saveError: string = '';
  @State saveInitialName: string = '';
  @State unsavedVisible: boolean = false;
  @State toastMessage: string = '';
  @State toastKind: string = 'success';
  @State exitAfterSave: boolean = false;
  private repository: PlanRepository | undefined = undefined;
  private engine: EditorEngine | undefined = undefined;
  private clock: Clock = new SystemClock();
  private ids: IdSource = new SystemIdSource();
  private toastTimer: number = -1;

  aboutToAppear(): void {
    const dir = AppStorage.get<string>('filesDir');
    if (dir === undefined) {
      this.loading = false;
      this.storageError = '应用私有目录尚未就绪';
      return;
    }
    this.repository = new PlanRepository(new FilePlanStore(dir), this.clock);
    this.reloadPlans();
  }

  onBackPress(): boolean {
    if (this.saveVisible) {
      if (!this.saveBusy) {
        this.cancelSave();
      }
      return true;
    }
    if (this.unsavedVisible) {
      this.unsavedVisible = false;
      return true;
    }
    if (this.screen === 'editor') {
      this.handleEditorBack();
      return true;
    }
    if (this.screen === 'template') {
      this.go('home');
      return true;
    }
    return false;
  }

  private async reloadPlans(): Promise<void> {
    if (this.repository === undefined) {
      return;
    }
    this.loading = true;
    const result = await this.repository.list();
    if (result.ok && result.value !== undefined) {
      this.plans = result.value.plans;
      this.warnings = result.value.warnings;
      this.storageError = '';
    } else {
      this.storageError = result.error === undefined ? '读取方案失败' : result.error.message;
    }
    this.loading = false;
  }

  private go(next: string): void {
    animateTo({ duration: 130, curve: Curve.EaseIn }, () => {
      this.screenOpacity = 0;
      this.screenShift = -10;
    });
    setTimeout(() => {
      this.screen = next;
      this.screenShift = 14;
      this.screenOpacity = 0;
      animateTo({ duration: AppMotion.base, curve: Curve.Friction }, () => {
        this.screenOpacity = 1;
        this.screenShift = 0;
      });
    }, 140);
  }

  private showToast(message: string, kind: string): void {
    this.toastMessage = message;
    this.toastKind = kind;
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout(() => {
      this.toastMessage = '';
      this.toastTimer = -1;
    }, 2300);
  }

  private applyView(result: OperationResult<EditorViewState>): void {
    if (result.ok && result.value !== undefined) {
      this.editorView = result.value;
    }
  }

  private openTemplatePicker(): void {
    this.selectedTemplateId = '';
    this.go('template');
  }

  private chooseTemplate(id: string): void {
    this.selectedTemplateId = id;
  }

  private createPlan(): void {
    if (this.selectedTemplateId.length === 0) {
      return;
    }
    const created = EditorEngine.create(this.selectedTemplateId, this.clock, this.ids);
    if (!created.ok || created.value === undefined) {
      this.showToast('无法创建方案', 'error');
      return;
    }
    this.engine = created.value;
    this.editorView = created.value.view();
    this.saveInitialName = '';
    this.go('editor');
  }

  private async openPlan(planId: string): Promise<void> {
    if (this.repository === undefined) {
      return;
    }
    const loaded = await this.repository.load(planId);
    if (!loaded.ok || loaded.value === undefined) {
      this.storageError = loaded.error === undefined ? '无法打开方案' : loaded.error.message;
      return;
    }
    const opened = EditorEngine.open(loaded.value, this.clock, this.ids);
    if (!opened.ok || opened.value === undefined) {
      this.storageError = '方案无法编辑';
      return;
    }
    this.engine = opened.value;
    this.editorView = opened.value.view();
    this.saveInitialName = loaded.value.name;
    this.go('editor');
  }

  private handleEditorBack(): void {
    if (this.editorView.isSaving) {
      this.showToast('正在保存，请稍候', 'success');
      return;
    }
    if (this.editorView.isDirty) {
      this.unsavedVisible = true;
      return;
    }
    this.leaveEditor();
  }

  private leaveEditor(): void {
    if (this.engine !== undefined) {
      this.engine.dispose();
      this.engine = undefined;
    }
    this.unsavedVisible = false;
    this.saveVisible = false;
    this.saveError = '';
    this.exitAfterSave = false;
    this.go('home');
    this.reloadPlans();
  }

  private openSave(): void {
    if (this.engine === undefined) {
      return;
    }
    const template = TemplateCatalog.find(this.editorView.plan.templateId);
    const templateName = template === undefined ? '空间' : template.name;
    this.saveInitialName = this.editorView.plan.name.length > 0
      ? this.editorView.plan.name
      : Formatter.suggestedName(templateName, this.plans.length);
    this.saveError = '';
    this.saveVisible = true;
  }

  private cancelSave(): void {
    if (this.saveBusy) {
      return;
    }
    this.saveVisible = false;
    this.saveError = '';
    if (this.exitAfterSave) {
      this.exitAfterSave = false;
      this.unsavedVisible = true;
    }
  }

  private async confirmSave(rawName: string): Promise<void> {
    if (this.engine === undefined || this.repository === undefined) {
      this.saveError = '本地存储尚未就绪';
      return;
    }
    const prepared = this.engine.prepareSave(rawName);
    if (!prepared.ok || prepared.value === undefined) {
      this.saveError = prepared.error === undefined ? '名称不合法' : prepared.error.message;
      return;
    }
    this.saveError = '';
    this.saveBusy = true;
    this.engine.beginSave();
    this.editorView = this.engine.view();
    const saved = await this.repository.save(prepared.value);
    if (saved.ok && saved.value !== undefined) {
      this.engine.acceptSave(saved.value);
      this.editorView = this.engine.view();
      this.saveBusy = false;
      this.saveVisible = false;
      this.saveError = '';
      this.showToast('已保存', 'success');
      await this.reloadPlans();
      if (this.exitAfterSave) {
        this.exitAfterSave = false;
        this.leaveEditor();
      }
    } else {
      this.engine.failSave();
      this.editorView = this.engine.view();
      this.saveBusy = false;
      this.saveError = saved.error === undefined ? '保存失败' : saved.error.message;
      this.showToast('保存失败，布局仍保留', 'error');
    }
  }

  private startSaveAndExit(): void {
    this.unsavedVisible = false;
    this.exitAfterSave = true;
    this.openSave();
  }

  private discardAndLeave(): void {
    this.leaveEditor();
  }

  private mutateEditor(command: () => OperationResult<EditorViewState>): void {
    if (this.engine === undefined) {
      return;
    }
    this.applyView(command());
  }

  @Builder
  homeScreen() {
    HomeScreen({
      plans: this.plans,
      loading: this.loading,
      warnings: this.warnings,
      storageError: this.storageError,
      onNew: () => {
        this.openTemplatePicker();
      },
      onOpen: (id: string) => {
        this.openPlan(id);
      },
      onRetry: () => {
        this.reloadPlans();
      }
    })
  }

  @Builder
  templateScreen() {
    TemplateScreen({
      selectedId: this.selectedTemplateId,
      onSelect: (id: string) => {
        this.chooseTemplate(id);
      },
      onBack: () => {
        this.go('home');
      },
      onCreate: () => {
        this.createPlan();
      }
    })
  }

  @Builder
  editorScreen() {
    EditorScreen({
      view: this.editorView,
      saveVisible: this.saveVisible,
      saveBusy: this.saveBusy,
      saveError: this.saveError,
      saveInitialName: this.saveInitialName,
      unsavedVisible: this.unsavedVisible,
      toastMessage: this.toastMessage,
      toastKind: this.toastKind,
      onBack: () => {
        this.handleEditorBack();
      },
      onOpenSave: () => {
        this.openSave();
      },
      onUndo: () => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.undo());
      },
      onRedo: () => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.redo());
      },
      onAdd: (typeId: string) => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.add(typeId));
      },
      onSelect: (id: string) => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.select(id));
      },
      onClearSelection: () => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.clearSelection());
      },
      onItemDragStart: (id: string) => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.beginDrag(id));
      },
      onItemDragUpdate: (deltaX: number, deltaY: number) => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.updateDrag(deltaX, deltaY));
      },
      onItemDragEnd: () => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.endDrag());
      },
      onItemDragCancel: () => {
        this.mutateEditor(() => this.engine === undefined
          ? OperationResult.success(this.editorView) : this.engine.cancelDrag());
      },
      onScaleOut: () => {
        this.mutateEditor(() => {
          const item = this.engine?.selectedItem();
          return this.engine === undefined || item === undefined
            ? OperationResult.success(this.editorView)
            : this.engine.scaleBy(item.id, -0.1);
        });
      },
      onScaleIn: () => {
        this.mutateEditor(() => {
          const item = this.engine?.selectedItem();
          return this.engine === undefined || item === undefined
            ? OperationResult.success(this.editorView)
            : this.engine.scaleBy(item.id, 0.1);
        });
      },
      onRotate: () => {
        this.mutateEditor(() => {
          const item = this.engine?.selectedItem();
          return this.engine === undefined || item === undefined
            ? OperationResult.success(this.editorView)
            : this.engine.rotate(item.id, 90);
        });
      },
      onDelete: () => {
        this.mutateEditor(() => {
          const item = this.engine?.selectedItem();
          return this.engine === undefined || item === undefined
            ? OperationResult.success(this.editorView)
            : this.engine.remove(item.id);
        });
      },
      onCancelSave: () => {
        this.cancelSave();
      },
      onConfirmSave: (name: string) => {
        this.confirmSave(name);
      },
      onContinueEditing: () => {
        this.unsavedVisible = false;
      },
      onDiscard: () => {
        this.discardAndLeave();
      },
      onSaveAndExit: () => {
        this.startSaveAndExit();
      }
    })
  }

  build() {
    Stack() {
      if (this.screen === 'home') {
        Stack() {
          this.homeScreen()
        }
        .width('100%')
        .height('100%')
        .opacity(this.screenOpacity)
        .translate({ y: this.screenShift })
      } else if (this.screen === 'template') {
        Stack() {
          this.templateScreen()
        }
        .width('100%')
        .height('100%')
        .opacity(this.screenOpacity)
        .translate({ y: this.screenShift })
      } else {
        Stack() {
          this.editorScreen()
        }
        .width('100%')
        .height('100%')
        .opacity(this.screenOpacity)
        .translate({ y: this.screenShift })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bg)
  }
}

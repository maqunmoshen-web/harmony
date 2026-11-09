import { EditorViewState, PlanSummary, SpaceConstants } from '../model/SpacePlan';
import { OperationResult } from '../model/Errors';
import { EditorStore } from '../state/EditorStore';
import { PlanRepository } from '../repository/PlanRepository';
import { FilePlanStore } from '../platform/FileStore';
import { Clock, SystemClock, SystemIdSource, UniqueIdSource } from '../platform/Ids';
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
  @State pageActive: boolean = true;
  private repository: PlanRepository | undefined = undefined;
  private engine: EditorStore | undefined = undefined;
  private clock: Clock = new SystemClock();
  private ids: UniqueIdSource = new UniqueIdSource(new SystemIdSource());
  private toastTimer: number = -1;
  private navigationTimer: number = -1;
  private unsubscribeEditor: (() => void) | undefined = undefined;
  private disposed: boolean = false;
  private loadRevision: number = 0;
  private openRevision: number = 0;

  onPageShow(): void {
    this.pageActive = true;
  }

  onPageHide(): void {
    this.pageActive = false;
    this.engine?.cancelDrag();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.pageActive = false;
    this.loadRevision += 1;
    this.openRevision += 1;
    if (this.navigationTimer >= 0) {
      clearTimeout(this.navigationTimer);
    }
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.detachEditor();
  }

  private detachEditor(): void {
    if (this.unsubscribeEditor !== undefined) {
      this.unsubscribeEditor();
      this.unsubscribeEditor = undefined;
    }
    this.engine?.dispose();
    this.engine = undefined;
  }

  private attachEditor(store: EditorStore): void {
    this.detachEditor();
    this.engine = store;
    this.unsubscribeEditor = store.subscribe((view: EditorViewState) => {
      if (!this.disposed && this.engine === store) {
        this.editorView = view;
      }
    });
  }

  aboutToAppear(): void {
    this.disposed = false;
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
    const revision = ++this.loadRevision;
    const result = await this.repository.list();
    if (this.disposed || revision !== this.loadRevision) {
      return;
    }
    if (result.ok && result.value !== undefined) {
      this.plans = result.value.plans;
      this.ids.reserve(result.value.existingIds);
      this.warnings = result.value.warnings;
      this.storageError = '';
    } else {
      this.storageError = result.error === undefined ? '读取方案失败' : result.error.message;
    }
    this.loading = false;
  }

  private go(next: string): void {
    if (this.disposed) {
      return;
    }
    if (this.navigationTimer >= 0) {
      clearTimeout(this.navigationTimer);
    }
    animateTo({ duration: 130, curve: Curve.EaseIn }, () => {
      this.screenOpacity = 0;
      this.screenShift = -10;
    });
    this.navigationTimer = setTimeout(() => {
      this.navigationTimer = -1;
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

  private openTemplatePicker(): void {
    if (this.engine?.isSaving()) {
      return;
    }
    this.openRevision += 1;
    this.selectedTemplateId = '';
    this.go('template');
  }

  private chooseTemplate(id: string): void {
    this.selectedTemplateId = id;
  }

  private createPlan(): void {
    if (this.selectedTemplateId.length === 0 || this.engine?.isSaving()) {
      return;
    }
    if (this.loading || this.storageError.length > 0) {
      this.showToast(this.loading ? '正在读取本地方案，请稍候' : '请返回首页重试读取本地方案', 'error');
      return;
    }
    const created = EditorStore.create(this.selectedTemplateId, this.clock, this.ids);
    if (!created.ok || created.value === undefined) {
      this.showToast('无法创建方案', 'error');
      return;
    }
    this.attachEditor(created.value);
    this.saveInitialName = '';
    this.go('editor');
  }

  private async openPlan(planId: string): Promise<void> {
    if (this.repository === undefined || this.engine?.isSaving() || this.loading) {
      return;
    }
    const revision = ++this.openRevision;
    const loaded = await this.repository.load(planId);
    if (this.disposed || revision !== this.openRevision || this.screen !== 'home') {
      return;
    }
    if (!loaded.ok || loaded.value === undefined) {
      this.storageError = loaded.error === undefined ? '无法打开方案' : loaded.error.message;
      return;
    }
    const opened = EditorStore.open(loaded.value, this.clock, this.ids);
    if (!opened.ok || opened.value === undefined) {
      this.storageError = '方案无法编辑';
      return;
    }
    this.attachEditor(opened.value);
    this.saveInitialName = loaded.value.name;
    this.go('editor');
  }

  private handleEditorBack(): void {
    if (this.editorView.isSaving) {
      this.showToast('正在保存，请稍候', 'success');
      return;
    }
    this.engine?.cancelDrag();
    if (this.editorView.isDirty) {
      this.unsavedVisible = true;
      return;
    }
    this.leaveEditor();
  }

  private leaveEditor(): void {
    if (this.engine?.isSaving()) {
      return;
    }
    this.detachEditor();
    this.unsavedVisible = false;
    this.saveVisible = false;
    this.saveError = '';
    this.exitAfterSave = false;
    this.go('home');
    this.reloadPlans();
  }

  private openSave(): void {
    if (this.engine === undefined || !this.engine.isEditable() || this.saveBusy) {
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
    if (this.saveBusy || this.disposed) {
      return;
    }
    if (this.engine === undefined || this.repository === undefined) {
      this.saveError = '本地存储尚未就绪';
      return;
    }
    const store = this.engine;
    if (!store.isEditable()) {
      return;
    }
    const prepared = store.prepareSave(rawName);
    if (!prepared.ok || prepared.value === undefined) {
      this.saveError = prepared.error === undefined ? '名称不合法' : prepared.error.message;
      return;
    }
    this.saveError = '';
    if (!store.beginSave()) {
      return;
    }
    this.saveBusy = true;
    const saved = await this.repository.save(prepared.value);
    if (this.disposed || this.engine !== store) {
      return;
    }
    if (saved.ok && saved.value !== undefined) {
      store.acceptSave(saved.value);
      this.saveBusy = false;
      this.saveVisible = false;
      this.saveError = '';
      this.showToast('已保存', 'success');
      await this.reloadPlans();
      if (this.disposed || this.engine !== store) {
        return;
      }
      if (this.exitAfterSave) {
        this.exitAfterSave = false;
        this.leaveEditor();
      }
    } else {
      store.failSave();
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
    const result = command();
    if (!result.ok && result.error !== undefined) {
      this.showToast(result.error.message, 'error');
    }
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
      active: this.pageActive,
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
            : this.engine.scaleBy(item.id, -SpaceConstants.SCALE_STEP);
        });
      },
      onScaleIn: () => {
        this.mutateEditor(() => {
          const item = this.engine?.selectedItem();
          return this.engine === undefined || item === undefined
            ? OperationResult.success(this.editorView)
            : this.engine.scaleBy(item.id, SpaceConstants.SCALE_STEP);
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

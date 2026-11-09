import { Conflict, EditorViewState, PlanSummary, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { EditorStore } from './EditorStore';
import { Clock, UniqueIdSource } from '../platform/Ids';
import { PlanListResult, PlanRepositoryPort, ReadWarning } from '../repository/PlanRepository';

export class HomeState {
  status: string = 'LOADING';
  plans: PlanSummary[] = [];
  warnings: ReadWarning[] = [];
  error: string = '';
}

export class SaveDialogState {
  draftName: string = '';
  validationMessage: string = '';
  isVisible: boolean = false;
}

export class AppViewState {
  screen: string = 'home';
  home: HomeState = new HomeState();
  editor: EditorViewState = EditorViewState.empty();
  sessionId: number = 0;
  selectedTemplateId: string = '';
  saveDialog: SaveDialogState = new SaveDialogState();
  unsavedVisible: boolean = false;
  opening: boolean = false;
  pageError: string = '';
  toastMessage: string = '';
  toastKind: string = 'success';
  toastRevision: number = 0;
  active: boolean = true;
}

export type AppListener = (state: AppViewState) => void;

/** Owns navigation and asynchronous sessions; the page only renders snapshots. */
export class AppController {
  private repository: PlanRepositoryPort | undefined;
  private clock: Clock;
  private ids: UniqueIdSource;
  private state: AppViewState = new AppViewState();
  private store: EditorStore | undefined = undefined;
  private unsubscribeEditor: (() => void) | undefined = undefined;
  private listeners: AppListener[] = [];
  private disposed: boolean = false;
  private loadRevision: number = 0;
  private openRevision: number = 0;
  private nextSessionId: number = 0;
  private exitAfterSave: boolean = false;

  constructor(repository: PlanRepositoryPort | undefined, clock: Clock, ids: UniqueIdSource) {
    this.repository = repository;
    this.clock = clock;
    this.ids = ids;
  }

  view(): AppViewState {
    const copy = new AppViewState();
    copy.screen = this.state.screen;
    copy.home.status = this.state.home.status;
    copy.home.error = this.state.home.error;
    copy.home.plans = this.state.home.plans.map((entry: PlanSummary) =>
      new PlanSummary(entry.plan.clone(), entry.conflicts, entry.overlaps));
    copy.home.warnings = this.state.home.warnings.map((warning: ReadWarning) =>
      new ReadWarning(warning.planId, warning.code, warning.message));
    const editor = this.state.editor;
    copy.editor = new EditorViewState(editor.plan.clone(), editor.selectedItemId, editor.canUndo,
      editor.canRedo, editor.isDirty, editor.isSaving,
      editor.conflicts.map((conflict: Conflict) => new Conflict(conflict.kind, conflict.itemIds.slice())),
      editor.revision, editor.isDragging);
    copy.sessionId = this.state.sessionId;
    copy.selectedTemplateId = this.state.selectedTemplateId;
    copy.saveDialog.draftName = this.state.saveDialog.draftName;
    copy.saveDialog.validationMessage = this.state.saveDialog.validationMessage;
    copy.saveDialog.isVisible = this.state.saveDialog.isVisible;
    copy.unsavedVisible = this.state.unsavedVisible;
    copy.opening = this.state.opening;
    copy.pageError = this.state.pageError;
    copy.toastMessage = this.state.toastMessage;
    copy.toastKind = this.state.toastKind;
    copy.toastRevision = this.state.toastRevision;
    copy.active = this.state.active;
    return copy;
  }

  subscribe(listener: AppListener): () => void {
    if (this.disposed) {
      return () => {};
    }
    this.listeners.push(listener);
    listener(this.view());
    return () => {
      const index = this.listeners.indexOf(listener);
      if (index >= 0) {
        this.listeners.splice(index, 1);
      }
    };
  }

  private publish(): void {
    const listeners = this.listeners.slice();
    for (let i = 0; i < listeners.length; i++) {
      if (!this.disposed && this.listeners.indexOf(listeners[i]) >= 0) {
        listeners[i](this.view());
      }
    }
  }

  private toast(message: string, kind: string): void {
    this.state.toastMessage = message;
    this.state.toastKind = kind;
    this.state.toastRevision += 1;
  }

  clearToast(revision: number): void {
    if (this.disposed || revision !== this.state.toastRevision) {
      return;
    }
    this.state.toastMessage = '';
    this.publish();
  }

  async reloadPlans(): Promise<void> {
    if (this.disposed) {
      return;
    }
    const revision = ++this.loadRevision;
    this.state.home.status = 'LOADING';
    this.state.home.error = '';
    this.publish();
    let result: OperationResult<PlanListResult>;
    try {
      result = this.repository === undefined
        ? OperationResult.failure<PlanListResult>(ErrorCode.READ_FAILED, '应用私有目录尚未就绪')
        : await this.repository.list();
    } catch (error) {
      result = OperationResult.failure<PlanListResult>(ErrorCode.READ_FAILED, '无法读取方案目录，请重试');
    }
    if (this.disposed || revision !== this.loadRevision) {
      return;
    }
    if (result.ok && result.value !== undefined) {
      this.state.home.plans = result.value.plans.map((summary: PlanSummary) =>
        new PlanSummary(summary.plan.clone(), summary.conflicts, summary.overlaps));
      this.state.home.warnings = result.value.warnings;
      this.ids.reserve(result.value.existingIds);
      this.state.home.status = this.state.home.plans.length === 0 ? 'EMPTY' : 'READY';
    } else {
      this.state.home.status = 'ERROR';
      this.state.home.error = result.error === undefined ? '读取方案失败' : result.error.message;
    }
    this.publish();
  }

  openNewSpace(): void {
    if (this.disposed || this.state.screen !== 'home' || !this.state.active) {
      return;
    }
    this.openRevision += 1;
    this.state.opening = false;
    this.state.pageError = '';
    this.state.selectedTemplateId = '';
    this.state.screen = 'template';
    this.publish();
  }

  chooseTemplate(templateId: string): void {
    if (this.disposed || this.state.screen !== 'template' || !this.state.active) {
      return;
    }
    this.state.selectedTemplateId = templateId;
    this.publish();
  }

  createPlan(): void {
    if (this.disposed || this.state.screen !== 'template' || !this.state.active) {
      return;
    }
    if (this.state.home.status === 'LOADING' || this.state.home.status === 'ERROR') {
      this.state.pageError = this.state.home.status === 'LOADING'
        ? '正在读取本地方案，请稍候' : '请返回首页重试读取本地方案';
      this.publish();
      return;
    }
    const created = EditorStore.create(this.state.selectedTemplateId, this.clock, this.ids);
    if (!created.ok || created.value === undefined) {
      this.state.pageError = created.error === undefined ? '无法创建方案' : created.error.message;
      this.publish();
      return;
    }
    this.attachEditor(created.value);
  }

  async openPlan(planId: string): Promise<void> {
    if (this.disposed || this.state.screen !== 'home' || !this.state.active ||
      this.state.opening || this.state.home.status === 'LOADING' || this.repository === undefined) {
      return;
    }
    const revision = ++this.openRevision;
    this.state.opening = true;
    this.state.pageError = '';
    this.publish();
    let loaded: OperationResult<SpacePlan>;
    try {
      loaded = await this.repository.load(planId);
    } catch (error) {
      loaded = OperationResult.failure<SpacePlan>(ErrorCode.READ_FAILED, '无法打开方案，请重试');
    }
    if (this.disposed || revision !== this.openRevision || this.state.screen !== 'home') {
      return;
    }
    this.state.opening = false;
    if (!loaded.ok || loaded.value === undefined) {
      this.state.pageError = loaded.error === undefined ? '无法打开方案' : loaded.error.message;
      this.publish();
      return;
    }
    const opened = EditorStore.open(loaded.value, this.clock, this.ids);
    if (!opened.ok || opened.value === undefined) {
      this.state.pageError = opened.error === undefined ? '方案无法编辑' : opened.error.message;
      this.publish();
      return;
    }
    this.attachEditor(opened.value);
  }

  private attachEditor(store: EditorStore): void {
    this.detachEditor();
    this.store = store;
    this.state.sessionId = ++this.nextSessionId;
    this.state.screen = 'editor';
    this.state.pageError = '';
    this.state.saveDialog = new SaveDialogState();
    this.state.unsavedVisible = false;
    this.exitAfterSave = false;
    this.unsubscribeEditor = store.subscribe((view: EditorViewState) => {
      if (!this.disposed && this.store === store) {
        this.state.editor = view;
        this.publish();
      }
    });
  }

  private detachEditor(): void {
    // Cancel the gesture before releasing its subscribers and frame owner.
    this.store?.cancelDrag();
    this.unsubscribeEditor?.();
    this.unsubscribeEditor = undefined;
    this.store?.dispose();
    this.store = undefined;
  }

  edit(command: (store: EditorStore) => OperationResult<EditorViewState>): void {
    if (this.disposed || !this.state.active || this.state.screen !== 'editor' ||
      this.state.saveDialog.isVisible || this.state.unsavedVisible || this.store === undefined ||
      this.store.isSaving()) {
      return;
    }
    const result = command(this.store);
    if (!result.ok && result.error !== undefined) {
      this.toast(result.error.message, 'error');
      this.publish();
    }
  }

  openSave(): void {
    if (this.disposed || !this.state.active || this.state.screen !== 'editor' ||
      this.store === undefined || !this.store.isEditable() || this.state.saveDialog.isVisible) {
      return;
    }
    this.state.saveDialog.draftName = this.state.editor.plan.name;
    this.state.saveDialog.validationMessage = '';
    this.state.saveDialog.isVisible = true;
    this.publish();
  }

  changeSaveName(name: string): void {
    if (this.disposed || !this.state.saveDialog.isVisible || this.state.editor.isSaving) {
      return;
    }
    this.state.saveDialog.draftName = name;
    this.state.saveDialog.validationMessage = '';
    this.publish();
  }

  cancelSave(): void {
    if (this.disposed || this.state.editor.isSaving) {
      return;
    }
    this.state.saveDialog.isVisible = false;
    this.state.saveDialog.validationMessage = '';
    this.state.unsavedVisible = this.exitAfterSave;
    this.exitAfterSave = false;
    this.publish();
  }

  async saveCurrent(name: string): Promise<void> {
    const store = this.store;
    if (this.disposed || !this.state.active || this.state.screen !== 'editor' ||
      !this.state.saveDialog.isVisible || store === undefined || !store.isEditable()) {
      return;
    }
    this.state.saveDialog.draftName = name;
    const prepared = store.prepareSave(name);
    if (!prepared.ok || prepared.value === undefined) {
      this.state.saveDialog.validationMessage = prepared.error === undefined ? '名称不合法' : prepared.error.message;
      this.publish();
      return;
    }
    this.state.saveDialog.validationMessage = '';
    if (!store.beginSave()) {
      return;
    }
    const session = this.state.sessionId;
    let saved: OperationResult<SpacePlan>;
    try {
      saved = this.repository === undefined
        ? OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '本地存储尚未就绪')
        : await this.repository.save(prepared.value);
    } catch (error) {
      saved = OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '保存失败，请重试');
    }
    if (this.disposed || this.store !== store || session !== this.state.sessionId) {
      return;
    }
    if (!saved.ok || saved.value === undefined) {
      store.failSave();
      this.state.saveDialog.validationMessage = saved.error === undefined ? '保存失败' : saved.error.message;
      this.toast('保存失败，布局仍保留', 'error');
      this.publish();
      return;
    }
    store.acceptSave(saved.value);
    this.state.saveDialog.isVisible = false;
    this.state.saveDialog.validationMessage = '';
    this.toast('已保存', 'success');
    if (this.exitAfterSave) {
      // Leave synchronously: a slow list refresh must not discard later edits.
      this.leaveEditor();
    } else {
      this.publish();
      await this.reloadPlans();
    }
  }

  requestLeave(): boolean {
    if (this.disposed) {
      return true;
    }
    if (this.state.editor.isSaving && this.store !== undefined) {
      return true;
    }
    if (this.state.saveDialog.isVisible) {
      this.cancelSave();
      return true;
    }
    if (this.state.unsavedVisible) {
      this.resolveLeave('continue');
      return true;
    }
    if (this.state.screen === 'template') {
      this.state.screen = 'home';
      this.state.pageError = '';
      this.publish();
      return true;
    }
    if (this.state.screen !== 'editor') {
      return false;
    }
    this.store?.cancelDrag();
    if (this.state.editor.isDirty) {
      this.state.unsavedVisible = true;
      this.publish();
    } else {
      this.leaveEditor();
    }
    return true;
  }

  resolveLeave(choice: string): void {
    if (this.disposed || !this.state.unsavedVisible || this.state.editor.isSaving) {
      return;
    }
    if (choice === 'continue') {
      this.state.unsavedVisible = false;
      this.publish();
    } else if (choice === 'discard') {
      this.leaveEditor();
    } else if (choice === 'save') {
      this.state.unsavedVisible = false;
      this.exitAfterSave = true;
      this.openSave();
    }
  }

  private leaveEditor(): void {
    this.detachEditor();
    this.state.editor = EditorViewState.empty();
    this.state.sessionId = 0;
    this.state.screen = 'home';
    this.state.saveDialog = new SaveDialogState();
    this.state.unsavedVisible = false;
    this.exitAfterSave = false;
    this.publish();
    this.reloadPlans();
  }

  setActive(active: boolean): void {
    if (this.disposed || this.state.active === active) {
      return;
    }
    this.state.active = active;
    if (!active) {
      this.openRevision += 1;
      this.state.opening = false;
      this.store?.cancelDrag();
    }
    this.publish();
  }

  dispose(): void {
    this.disposed = true;
    this.loadRevision += 1;
    this.openRevision += 1;
    this.detachEditor();
    this.listeners = [];
  }
}

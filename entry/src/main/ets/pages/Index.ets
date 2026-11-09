import { EditorViewState, SpaceConstants } from '../model/SpacePlan';
import { OperationResult } from '../model/Errors';
import { AppController, AppViewState } from '../state/AppController';
import { EditorStore } from '../state/EditorStore';
import { PlanRepository, ReadWarning } from '../repository/PlanRepository';
import { FilePlanStore } from '../platform/FileStore';
import { SystemClock, SystemIdSource, UniqueIdSource } from '../platform/Ids';
import { AppColors, AppMotion } from '../theme/Tokens';
import { HomeScreen } from './HomeScreen';
import { TemplateScreen } from './TemplateScreen';
import { EditorScreen } from './EditorScreen';
import { ToastBar } from '../components/Toast';

@Entry
@Component
struct Index {
  @State app: AppViewState = new AppViewState();
  @State screen: string = 'home';
  @State screenOpacity: number = 1;
  @State screenShift: number = 0;
  @State pageActive: boolean = true;
  @StorageLink('appActive') @Watch('syncActive') abilityActive: boolean = true;
  private controller: AppController | undefined = undefined;
  private unsubscribe: (() => void) | undefined = undefined;
  private toastTimer: number = -1;
  private navigationTimer: number = -1;
  private requestedScreen: string = 'home';
  private disposed: boolean = false;
  private pageVisible: boolean = true;

  aboutToAppear(): void {
    this.disposed = false;
    const dir = AppStorage.get<string>('filesDir');
    const clock = new SystemClock();
    const repository = dir === undefined ? undefined : new PlanRepository(new FilePlanStore(dir), clock);
    this.controller = new AppController(repository, clock, new UniqueIdSource(new SystemIdSource()));
    this.unsubscribe = this.controller.subscribe((state: AppViewState) => {
      if (this.disposed) {
        return;
      }
      const previousToast = this.app.toastRevision;
      this.app = state;
      if (this.requestedScreen !== state.screen) {
        this.go(state.screen);
      }
      if (state.toastRevision !== previousToast && state.toastMessage.length > 0) {
        this.scheduleToast(state.toastRevision);
      }
    });
    this.syncActive();
    this.controller.reloadPlans();
  }

  onPageShow(): void {
    this.pageVisible = true;
    this.syncActive();
  }

  onPageHide(): void {
    this.pageVisible = false;
    this.syncActive();
  }

  private syncActive(): void {
    this.pageActive = this.pageVisible && this.abilityActive && !this.disposed;
    this.controller?.setActive(this.pageActive);
    if (!this.pageActive) {
      this.cancelTimers();
      this.screen = this.requestedScreen;
      this.screenOpacity = 1;
      this.screenShift = 0;
    } else if (this.app.toastMessage.length > 0) {
      this.scheduleToast(this.app.toastRevision);
    }
  }

  private cancelTimers(): void {
    if (this.navigationTimer >= 0) {
      clearTimeout(this.navigationTimer);
      this.navigationTimer = -1;
    }
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.pageActive = false;
    this.controller?.setActive(false);
    this.cancelTimers();
    this.unsubscribe?.();
    this.unsubscribe = undefined;
    this.controller?.dispose();
    this.controller = undefined;
  }

  onBackPress(): boolean {
    return this.controller === undefined ? false : this.controller.requestLeave();
  }

  private go(next: string): void {
    this.requestedScreen = next;
    if (this.navigationTimer >= 0) {
      clearTimeout(this.navigationTimer);
    }
    if (!this.pageActive) {
      this.screen = next;
      this.screenOpacity = 1;
      this.screenShift = 0;
      return;
    }
    animateTo({ duration: 130, curve: Curve.EaseIn }, () => {
      this.screenOpacity = 0;
      this.screenShift = -10;
    });
    this.navigationTimer = setTimeout(() => {
      this.navigationTimer = -1;
      if (this.disposed) {
        return;
      }
      this.screen = next;
      this.screenShift = 14;
      this.screenOpacity = 0;
      animateTo({ duration: AppMotion.base, curve: Curve.Friction }, () => {
        this.screenOpacity = 1;
        this.screenShift = 0;
      });
    }, 140);
  }

  private scheduleToast(revision: number): void {
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    if (!this.pageActive) {
      return;
    }
    this.toastTimer = setTimeout(() => {
      this.toastTimer = -1;
      this.controller?.clearToast(revision);
    }, 2300);
  }

  private edit(command: (store: EditorStore) => OperationResult<EditorViewState>): void {
    this.controller?.edit(command);
  }

  @Builder
  homeScreen() {
    HomeScreen({
      plans: this.app.home.plans,
      active: this.pageActive,
      loading: this.app.home.status === 'LOADING',
      warnings: this.app.home.warnings.length,
      warningMessages: this.app.home.warnings.map((warning: ReadWarning) => warning.message),
      storageError: this.app.home.error,
      pageError: this.app.pageError,
      opening: this.app.opening,
      onNew: () => { this.controller?.openNewSpace(); },
      onOpen: (id: string) => { this.controller?.openPlan(id); },
      onRetry: () => { this.controller?.reloadPlans(); }
    })
  }

  @Builder
  templateScreen() {
    TemplateScreen({
      selectedId: this.app.selectedTemplateId,
      active: this.pageActive,
      pageError: this.app.pageError,
      onSelect: (id: string) => { this.controller?.chooseTemplate(id); },
      onBack: () => { this.controller?.requestLeave(); },
      onCreate: () => { this.controller?.createPlan(); }
    })
  }

  @Builder
  editorScreen() {
    EditorScreen({
      view: this.app.editor,
      active: this.pageActive && this.app.screen === 'editor',
      saveVisible: this.app.saveDialog.isVisible,
      saveBusy: this.app.editor.isSaving,
      saveError: this.app.saveDialog.validationMessage,
      saveInitialName: this.app.saveDialog.draftName,
      unsavedVisible: this.app.unsavedVisible,
      onBack: () => { this.controller?.requestLeave(); },
      onOpenSave: () => { this.controller?.openSave(); },
      onUndo: () => { this.edit((store: EditorStore) => store.undo()); },
      onRedo: () => { this.edit((store: EditorStore) => store.redo()); },
      onAdd: (typeId: string) => { this.edit((store: EditorStore) => store.add(typeId)); },
      onSelect: (id: string) => { this.edit((store: EditorStore) => store.select(id)); },
      onClearSelection: () => { this.edit((store: EditorStore) => store.clearSelection()); },
      onItemDragStart: (id: string) => { this.edit((store: EditorStore) => store.beginDrag(id)); },
      onItemDragUpdate: (x: number, y: number) => { this.edit((store: EditorStore) => store.updateDrag(x, y)); },
      onItemDragEnd: () => { this.edit((store: EditorStore) => store.endDrag()); },
      onItemDragCancel: () => { this.edit((store: EditorStore) => store.cancelDrag()); },
      onScaleOut: () => {
        this.edit((store: EditorStore) => {
          const item = store.selectedItem();
          return item === undefined ? OperationResult.success(store.view())
            : store.scaleBy(item.id, -SpaceConstants.SCALE_STEP);
        });
      },
      onScaleIn: () => {
        this.edit((store: EditorStore) => {
          const item = store.selectedItem();
          return item === undefined ? OperationResult.success(store.view())
            : store.scaleBy(item.id, SpaceConstants.SCALE_STEP);
        });
      },
      onRotate: () => {
        this.edit((store: EditorStore) => {
          const item = store.selectedItem();
          return item === undefined ? OperationResult.success(store.view()) : store.rotate(item.id, 90);
        });
      },
      onDelete: () => {
        this.edit((store: EditorStore) => {
          const item = store.selectedItem();
          return item === undefined ? OperationResult.success(store.view()) : store.remove(item.id);
        });
      },
      onSaveNameChange: (name: string) => { this.controller?.changeSaveName(name); },
      onCancelSave: () => { this.controller?.cancelSave(); },
      onConfirmSave: (name: string) => { this.controller?.saveCurrent(name); },
      onContinueEditing: () => { this.controller?.resolveLeave('continue'); },
      onDiscard: () => { this.controller?.resolveLeave('discard'); },
      onSaveAndExit: () => { this.controller?.resolveLeave('save'); }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack() {
        if (this.screen === 'home') {
          this.homeScreen()
        } else if (this.screen === 'template') {
          this.templateScreen()
        } else {
          this.editorScreen()
        }
      }
      .width('100%')
      .height('100%')
      .opacity(this.screenOpacity)
      .translate({ y: this.screenShift })

      if (this.app.toastMessage.length > 0 && !this.app.saveDialog.isVisible) {
        Row() {
          ToastBar({ active: this.pageActive, message: this.app.toastMessage, kind: this.app.toastKind })
        }
        .margin({ bottom: this.screen === 'editor' ? 196 : 36 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bg)
  }
}

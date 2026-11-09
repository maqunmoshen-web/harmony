import { EditorEngine } from '../domain/EditorEngine';
import { Conflict, EditorViewState, PlacedItem, SpacePlan, SpaceTemplate } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Clock, IdSource } from '../platform/Ids';

export type EditorListener = (view: EditorViewState) => void;

/** Publishes isolated snapshots; no ArkUI, navigation or storage dependencies. */
export class EditorStore {
  private engine: EditorEngine;
  private listeners: EditorListener[] = [];
  private disposed: boolean = false;
  private lastRevision: number;

  private constructor(engine: EditorEngine) {
    this.engine = engine;
    this.lastRevision = engine.view().revision;
  }

  static create(templateId: string, clock: Clock, ids: IdSource): OperationResult<EditorStore> {
    const result = EditorEngine.create(templateId, clock, ids);
    if (!result.ok || result.value === undefined) {
      const error = result.error;
      return OperationResult.failure<EditorStore>(error === undefined ? ErrorCode.CORRUPT_DATA : error.code,
        error === undefined ? '无法创建编辑会话' : error.message);
    }
    return OperationResult.success(new EditorStore(result.value));
  }

  static open(plan: SpacePlan, clock: Clock, ids: IdSource): OperationResult<EditorStore> {
    const result = EditorEngine.open(plan, clock, ids);
    if (!result.ok || result.value === undefined) {
      const error = result.error;
      return OperationResult.failure<EditorStore>(error === undefined ? ErrorCode.CORRUPT_DATA : error.code,
        error === undefined ? '无法打开编辑会话' : error.message);
    }
    return OperationResult.success(new EditorStore(result.value));
  }

  subscribe(listener: EditorListener): () => void {
    if (this.disposed) {
      return () => {};
    }
    this.listeners.push(listener);
    listener(this.engine.view());
    return () => {
      const index = this.listeners.indexOf(listener);
      if (index >= 0) {
        this.listeners.splice(index, 1);
      }
    };
  }

  private publish(): void {
    const revision = this.engine.view().revision;
    if (this.disposed || revision === this.lastRevision) {
      return;
    }
    this.lastRevision = revision;
    const listeners = this.listeners.slice();
    for (let i = 0; i < listeners.length; i++) {
      if (!this.disposed && this.listeners.indexOf(listeners[i]) >= 0) {
        listeners[i](this.engine.view());
      }
    }
  }

  private complete(result: OperationResult<EditorViewState>): OperationResult<EditorViewState> {
    this.publish();
    return result;
  }

  view(): EditorViewState {
    return this.engine.view();
  }

  templateInfo(): SpaceTemplate {
    return this.engine.templateInfo();
  }

  currentPlan(): SpacePlan {
    return this.engine.currentPlan();
  }

  selectedItem(): PlacedItem | undefined {
    return this.engine.selectedItem();
  }

  canUndo(): boolean {
    return this.engine.canUndo();
  }

  canRedo(): boolean {
    return this.engine.canRedo();
  }

  isSaving(): boolean {
    return this.engine.isSaving();
  }

  isDragging(): boolean {
    return this.engine.isDragging();
  }

  isEditable(): boolean {
    return this.engine.isEditable();
  }

  conflicts(): Conflict[] {
    return this.engine.conflicts();
  }

  add(typeId: string): OperationResult<EditorViewState> {
    return this.complete(this.engine.add(typeId));
  }

  select(itemId: string): OperationResult<EditorViewState> {
    return this.complete(this.engine.select(itemId));
  }

  clearSelection(): OperationResult<EditorViewState> {
    return this.complete(this.engine.clearSelection());
  }

  move(itemId: string, x: number, y: number): OperationResult<EditorViewState> {
    return this.complete(this.engine.move(itemId, x, y));
  }

  transform(itemId: string, scale: number, rotation: number): OperationResult<EditorViewState> {
    return this.complete(this.engine.transform(itemId, scale, rotation));
  }

  rotate(itemId: string, delta: number): OperationResult<EditorViewState> {
    return this.complete(this.engine.rotate(itemId, delta));
  }

  scaleBy(itemId: string, delta: number): OperationResult<EditorViewState> {
    return this.complete(this.engine.scaleBy(itemId, delta));
  }

  remove(itemId: string): OperationResult<EditorViewState> {
    return this.complete(this.engine.remove(itemId));
  }

  undo(): OperationResult<EditorViewState> {
    return this.complete(this.engine.undo());
  }

  redo(): OperationResult<EditorViewState> {
    return this.complete(this.engine.redo());
  }

  beginDrag(itemId: string): OperationResult<EditorViewState> {
    return this.complete(this.engine.beginDrag(itemId));
  }

  updateDrag(deltaX: number, deltaY: number): OperationResult<EditorViewState> {
    return this.complete(this.engine.updateDrag(deltaX, deltaY));
  }

  endDrag(): OperationResult<EditorViewState> {
    return this.complete(this.engine.endDrag());
  }

  cancelDrag(): OperationResult<EditorViewState> {
    return this.complete(this.engine.cancelDrag());
  }

  prepareSave(rawName: string): OperationResult<SpacePlan> {
    return this.engine.prepareSave(rawName);
  }

  beginSave(): boolean {
    const started = this.engine.beginSave();
    this.publish();
    return started;
  }

  acceptSave(plan: SpacePlan): void {
    this.engine.acceptSave(plan);
    this.publish();
  }

  failSave(): void {
    this.engine.failSave();
    this.publish();
  }

  dispose(): void {
    this.disposed = true;
    this.listeners = [];
    this.engine.dispose();
  }
}

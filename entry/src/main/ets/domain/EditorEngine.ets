import {
  Conflict,
  EditorViewState,
  HistoryEntry,
  LayoutSnapshot,
  PlacedItem,
  SpaceConstants,
  SpacePlan,
  SpaceTemplate
} from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Validation } from '../model/Validation';
import { ItemCatalog } from '../catalog/ItemCatalog';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { Geometry, Point } from './Geometry';
import { HistoryManager } from './HistoryManager';
import { LayoutValidator } from './LayoutValidator';
import { Clock, IdSource } from '../platform/Ids';

export class EditorPhase {
  static readonly READY: string = 'READY';
  static readonly DRAGGING: string = 'DRAGGING';
  static readonly SAVING: string = 'SAVING';
  static readonly DISPOSED: string = 'DISPOSED';
}

export class EditorEngine {
  private plan: SpacePlan;
  private template: SpaceTemplate;
  private clock: Clock;
  private ids: IdSource;
  private selectedId: string = '';
  private history: HistoryManager = new HistoryManager();
  private savedPlan: SpacePlan | undefined = undefined;
  private phase: string = EditorPhase.READY;
  private revision: number = 0;
  private dragStart: LayoutSnapshot | undefined = undefined;
  private dragSelectedBefore: string = '';
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private dragItemId: string = '';

  private constructor(plan: SpacePlan, template: SpaceTemplate, clock: Clock, ids: IdSource) {
    this.plan = plan;
    this.template = template;
    this.clock = clock;
    this.ids = ids;
  }

  static create(templateId: string, clock: Clock, ids: IdSource): OperationResult<EditorEngine> {
    const template = TemplateCatalog.find(templateId);
    if (template === undefined) {
      return OperationResult.failure<EditorEngine>(ErrorCode.UNKNOWN_TEMPLATE, '未找到该空间模板');
    }
    const now = clock.now();
    const plan = new SpacePlan(SpaceConstants.SCHEMA_VERSION, ids.next('plan'), '',
      templateId, [], now, now);
    return OperationResult.success(new EditorEngine(plan, template, clock, ids));
  }

  static open(plan: SpacePlan, clock: Clock, ids: IdSource): OperationResult<EditorEngine> {
    const template = TemplateCatalog.find(plan.templateId);
    if (template === undefined) {
      return OperationResult.failure<EditorEngine>(ErrorCode.UNKNOWN_TEMPLATE, '方案使用了未知模板');
    }
    const engine = new EditorEngine(plan.clone(), template, clock, ids);
    engine.savedPlan = plan.clone();
    return OperationResult.success(engine);
  }

  templateInfo(): SpaceTemplate {
    return this.template;
  }

  currentPlan(): SpacePlan {
    return this.plan.clone();
  }

  selectedItem(): PlacedItem | undefined {
    return this.findItem(this.selectedId);
  }

  canUndo(): boolean {
    return this.history.canUndo();
  }

  canRedo(): boolean {
    return this.history.canRedo();
  }

  isSaving(): boolean {
    return this.phase === EditorPhase.SAVING;
  }

  view(): EditorViewState {
    const conflicts = LayoutValidator.check(this.template, this.plan.items);
    return new EditorViewState(this.plan.clone(), this.selectedId, this.history.canUndo(),
      this.history.canRedo(), this.computeDirty(), this.phase === EditorPhase.SAVING,
      conflicts, this.revision);
  }

  private findItem(itemId: string): PlacedItem | undefined {
    for (let i = 0; i < this.plan.items.length; i++) {
      if (this.plan.items[i].id === itemId) {
        return this.plan.items[i];
      }
    }
    return undefined;
  }

  private itemIndex(itemId: string): number {
    for (let i = 0; i < this.plan.items.length; i++) {
      if (this.plan.items[i].id === itemId) {
        return i;
      }
    }
    return -1;
  }

  private nextRevision(): void {
    this.revision += 1;
  }

  private commit(label: string, nextPlan: SpacePlan, nextSelected: string): EditorViewState {
    const before = new LayoutSnapshot(this.plan.templateId, this.plan.items);
    const after = new LayoutSnapshot(nextPlan.templateId, nextPlan.items);
    const selectedBefore = this.selectedId;
    this.plan = nextPlan;
    this.selectedId = nextSelected;
    this.history.push(new HistoryEntry(label, before, after, selectedBefore, nextSelected));
    this.nextRevision();
    return this.view();
  }

  private sameLayout(a: SpacePlan, b: SpacePlan): boolean {
    if (a.name !== b.name || a.templateId !== b.templateId || a.items.length !== b.items.length) {
      return false;
    }
    for (let i = 0; i < a.items.length; i++) {
      const x = a.items[i];
      const y = b.items[i];
      if (x.id !== y.id || x.typeId !== y.typeId || x.x !== y.x || x.y !== y.y ||
        x.baseWidth !== y.baseWidth || x.baseHeight !== y.baseHeight ||
        x.scale !== y.scale || x.rotation !== y.rotation) {
        return false;
      }
    }
    return true;
  }

  private computeDirty(): boolean {
    if (this.savedPlan === undefined || this.plan.name.length === 0) {
      return true;
    }
    return !this.sameLayout(this.plan, this.savedPlan);
  }

  add(typeId: string): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '当前状态不可编辑');
    }
    const type = ItemCatalog.find(typeId);
    if (type === undefined) {
      return OperationResult.failure<EditorViewState>(ErrorCode.UNKNOWN_ITEM_TYPE, '未找到该物件类型');
    }
    const item = new PlacedItem(this.ids.next('item'), type.id, this.template.width / 2,
      this.template.height / 2, type.baseWidth, type.baseHeight, 1.0, 0);
    const next = this.plan.clone();
    next.items.push(item);
    this.selectedId = item.id;
    const view = this.commit(`添加${type.name}`, next, item.id);
    return OperationResult.success(view);
  }

  select(itemId: string): OperationResult<EditorViewState> {
    if (itemId.length === 0) {
      this.selectedId = '';
      this.nextRevision();
      return OperationResult.success(this.view());
    }
    if (this.findItem(itemId) === undefined) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    if (this.selectedId !== itemId) {
      this.selectedId = itemId;
      this.nextRevision();
    }
    return OperationResult.success(this.view());
  }

  clearSelection(): OperationResult<EditorViewState> {
    if (this.selectedId.length > 0) {
      this.selectedId = '';
      this.nextRevision();
    }
    return OperationResult.success(this.view());
  }

  move(itemId: string, x: number, y: number): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '当前状态不可编辑');
    }
    if (!Validation.isFiniteNumber(x) || !Validation.isFiniteNumber(y)) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '坐标必须为有效数值');
    }
    const index = this.itemIndex(itemId);
    if (index < 0) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    const clamped = Geometry.clampCenter(this.template, x, y);
    return this.updateItem(itemId, (item: PlacedItem) => {
      if (item.x === clamped.x && item.y === clamped.y) {
        return false;
      }
      item.x = clamped.x;
      item.y = clamped.y;
      return true;
    }, '移动物件');
  }

  transform(itemId: string, scale: number, rotation: number): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '当前状态不可编辑');
    }
    if (!Validation.isValidScale(scale) || !Validation.isValidRotation(rotation)) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '缩放或角度超出允许范围');
    }
    const index = this.itemIndex(itemId);
    if (index < 0) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    return this.updateItem(itemId, (item: PlacedItem) => {
      if (item.scale === scale && item.rotation === rotation) {
        return false;
      }
      item.scale = scale;
      item.rotation = rotation;
      return true;
    }, '变换物件');
  }

  rotate(itemId: string, delta: number): OperationResult<EditorViewState> {
    const item = this.findItem(itemId);
    if (item === undefined) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    const nextRotation = (item.rotation + delta + 360) % 360;
    return this.transform(itemId, item.scale, nextRotation);
  }

  scaleBy(itemId: string, delta: number): OperationResult<EditorViewState> {
    const item = this.findItem(itemId);
    if (item === undefined) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    const stepped = Math.round((item.scale + delta) * 10) / 10;
    const clamped = Math.min(Math.max(stepped, SpaceConstants.SCALE_MIN), SpaceConstants.SCALE_MAX);
    return this.transform(itemId, clamped, item.rotation);
  }

  private updateItem(itemId: string, mutate: (item: PlacedItem) => boolean,
    label: string): OperationResult<EditorViewState> {
    const next = this.plan.clone();
    let changed = false;
    for (let i = 0; i < next.items.length; i++) {
      if (next.items[i].id === itemId) {
        changed = mutate(next.items[i]);
        break;
      }
    }
    if (!changed) {
      return OperationResult.success(this.view());
    }
    return OperationResult.success(this.commit(label, next, this.selectedId));
  }

  remove(itemId: string): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '当前状态不可编辑');
    }
    const index = this.itemIndex(itemId);
    if (index < 0) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    const next = this.plan.clone();
    next.items.splice(index, 1);
    this.selectedId = '';
    return OperationResult.success(this.commit('删除物件', next, ''));
  }

  undo(): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.success(this.view());
    }
    const entry = this.history.undo();
    if (entry === undefined) {
      return OperationResult.success(this.view());
    }
    this.restore(entry.before, entry.selectedBefore);
    return OperationResult.success(this.view());
  }

  redo(): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.success(this.view());
    }
    const entry = this.history.redo();
    if (entry === undefined) {
      return OperationResult.success(this.view());
    }
    this.restore(entry.after, entry.selectedAfter);
    return OperationResult.success(this.view());
  }

  private restore(snapshot: LayoutSnapshot, selected: string): void {
    const next = this.plan.clone();
    const items: PlacedItem[] = [];
    for (let i = 0; i < snapshot.items.length; i++) {
      items.push(snapshot.items[i].clone());
    }
    next.items = items;
    this.plan = next;
    this.selectedId = this.findItem(selected) === undefined ? '' : selected;
    this.nextRevision();
  }

  beginDrag(itemId: string): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.READY) {
      return OperationResult.failure<EditorViewState>(ErrorCode.INVALID_TRANSFORM, '当前状态不可编辑');
    }
    const item = this.findItem(itemId);
    if (item === undefined) {
      return OperationResult.failure<EditorViewState>(ErrorCode.ITEM_NOT_FOUND, '物件不存在');
    }
    this.dragStart = new LayoutSnapshot(this.plan.templateId, this.plan.items);
    this.dragSelectedBefore = this.selectedId;
    this.dragItemId = itemId;
    this.dragStartX = item.x;
    this.dragStartY = item.y;
    this.selectedId = itemId;
    this.phase = EditorPhase.DRAGGING;
    this.nextRevision();
    return OperationResult.success(this.view());
  }

  updateDrag(deltaX: number, deltaY: number): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.DRAGGING) {
      return OperationResult.success(this.view());
    }
    const clamped = Geometry.clampCenter(this.template, this.dragStartX + deltaX, this.dragStartY + deltaY);
    const next = this.plan.clone();
    for (let i = 0; i < next.items.length; i++) {
      if (next.items[i].id === this.dragItemId) {
        next.items[i].x = clamped.x;
        next.items[i].y = clamped.y;
        break;
      }
    }
    this.plan = next;
    this.nextRevision();
    return OperationResult.success(this.view());
  }

  endDrag(): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.DRAGGING || this.dragStart === undefined) {
      return OperationResult.success(this.view());
    }
    const item = this.findItem(this.dragItemId);
    const startItem = this.findSnapshotItem(this.dragStart, this.dragItemId);
    this.phase = EditorPhase.READY;
    if (item !== undefined && startItem !== undefined && (item.x !== startItem.x || item.y !== startItem.y)) {
      const after = new LayoutSnapshot(this.plan.templateId, this.plan.items);
      this.history.push(new HistoryEntry('拖动物件', this.dragStart, after,
        this.dragSelectedBefore, this.selectedId));
      this.nextRevision();
    }
    this.dragStart = undefined;
    return OperationResult.success(this.view());
  }

  cancelDrag(): OperationResult<EditorViewState> {
    if (this.phase !== EditorPhase.DRAGGING || this.dragStart === undefined) {
      return OperationResult.success(this.view());
    }
    const next = this.plan.clone();
    const items: PlacedItem[] = [];
    for (let i = 0; i < this.dragStart.items.length; i++) {
      items.push(this.dragStart.items[i].clone());
    }
    next.items = items;
    this.plan = next;
    this.selectedId = this.dragSelectedBefore;
    this.phase = EditorPhase.READY;
    this.dragStart = undefined;
    this.nextRevision();
    return OperationResult.success(this.view());
  }

  private findSnapshotItem(snapshot: LayoutSnapshot, itemId: string): PlacedItem | undefined {
    for (let i = 0; i < snapshot.items.length; i++) {
      if (snapshot.items[i].id === itemId) {
        return snapshot.items[i];
      }
    }
    return undefined;
  }

  prepareSave(rawName: string): OperationResult<SpacePlan> {
    const name = Validation.normalizeName(rawName);
    if (!Validation.isValidName(name)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.INVALID_NAME, '名称需为 1～30 个字符');
    }
    const candidate = this.plan.clone();
    candidate.name = name;
    candidate.updatedAt = this.clock.now();
    return OperationResult.success(candidate);
  }

  beginSave(): void {
    if (this.phase === EditorPhase.SAVING) {
      return;
    }
    this.phase = EditorPhase.SAVING;
    this.nextRevision();
  }

  acceptSave(savedPlan: SpacePlan): void {
    this.plan = savedPlan.clone();
    this.savedPlan = savedPlan.clone();
    this.phase = EditorPhase.READY;
    this.nextRevision();
  }

  failSave(): void {
    this.phase = EditorPhase.READY;
    this.nextRevision();
  }

  dispose(): void {
    this.phase = EditorPhase.DISPOSED;
  }

  conflicts(): Conflict[] {
    return LayoutValidator.check(this.template, this.plan.items);
  }

  defaultItemCenter(): Point {
    return new Point(this.template.width / 2, this.template.height / 2);
  }
}

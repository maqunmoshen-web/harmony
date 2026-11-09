/** Shared, serialisable domain model. Data only; behaviour lives in domain/. */

export class SpaceTemplate {
  id: string;
  name: string;
  width: number;
  height: number;
  backgroundKey: string;
  caption: string;

  constructor(id: string, name: string, width: number, height: number, backgroundKey: string, caption: string) {
    this.id = id;
    this.name = name;
    this.width = width;
    this.height = height;
    this.backgroundKey = backgroundKey;
    this.caption = caption;
  }
}

export class ItemType {
  id: string;
  name: string;
  baseWidth: number;
  baseHeight: number;
  visualKey: string;
  tint: string;

  constructor(id: string, name: string, baseWidth: number, baseHeight: number, visualKey: string, tint: string) {
    this.id = id;
    this.name = name;
    this.baseWidth = baseWidth;
    this.baseHeight = baseHeight;
    this.visualKey = visualKey;
    this.tint = tint;
  }
}

export class PlacedItem {
  id: string;
  typeId: string;
  x: number;
  y: number;
  baseWidth: number;
  baseHeight: number;
  scale: number;
  rotation: number;

  constructor(id: string, typeId: string, x: number, y: number, baseWidth: number,
    baseHeight: number, scale: number, rotation: number) {
    this.id = id;
    this.typeId = typeId;
    this.x = x;
    this.y = y;
    this.baseWidth = baseWidth;
    this.baseHeight = baseHeight;
    this.scale = scale;
    this.rotation = rotation;
  }

  clone(): PlacedItem {
    return new PlacedItem(this.id, this.typeId, this.x, this.y, this.baseWidth,
      this.baseHeight, this.scale, this.rotation);
  }
}

export class SpacePlan {
  schemaVersion: number;
  id: string;
  name: string;
  templateId: string;
  items: PlacedItem[];
  createdAt: string;
  updatedAt: string;

  constructor(schemaVersion: number, id: string, name: string, templateId: string,
    items: PlacedItem[], createdAt: string, updatedAt: string) {
    this.schemaVersion = schemaVersion;
    this.id = id;
    this.name = name;
    this.templateId = templateId;
    this.items = items;
    this.createdAt = createdAt;
    this.updatedAt = updatedAt;
  }

  clone(): SpacePlan {
    const copy: PlacedItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      copy.push(this.items[i].clone());
    }
    return new SpacePlan(this.schemaVersion, this.id, this.name, this.templateId,
      copy, this.createdAt, this.updatedAt);
  }
}

export class PlanSummary {
  plan: SpacePlan;
  conflicts: number;
  overlaps: number;

  constructor(plan: SpacePlan, conflicts: number, overlaps: number) {
    this.plan = plan;
    this.conflicts = conflicts;
    this.overlaps = overlaps;
  }
}

export class Conflict {
  kind: string;
  itemIds: string[];

  constructor(kind: string, itemIds: string[]) {
    this.kind = kind;
    this.itemIds = itemIds;
  }
}

export class ConflictKind {
  static readonly OUT_OF_BOUNDS: string = 'OUT_OF_BOUNDS';
  static readonly OVERLAP: string = 'OVERLAP';
}

export class SpaceConstants {
  static readonly SCHEMA_VERSION: number = 1;
  static readonly SCALE_MIN: number = 0.5;
  static readonly SCALE_MAX: number = 2.0;
  static readonly SCALE_STEP: number = 0.1;
  static readonly BOUND_TOLERANCE: number = 0.001;
  static readonly OVERLAP_THRESHOLD: number = 1.0;
  static readonly HISTORY_LIMIT: number = 50;
  static readonly NAME_MIN: number = 1;
  static readonly NAME_MAX: number = 30;
}

export class LayoutSnapshot {
  templateId: string;
  items: PlacedItem[];

  constructor(templateId: string, items: PlacedItem[]) {
    this.templateId = templateId;
    const copy: PlacedItem[] = [];
    for (let i = 0; i < items.length; i++) {
      copy.push(items[i].clone());
    }
    this.items = copy;
  }

  clone(): LayoutSnapshot {
    return new LayoutSnapshot(this.templateId, this.items);
  }
}

export class HistoryEntry {
  label: string;
  before: LayoutSnapshot;
  after: LayoutSnapshot;
  selectedBefore: string;
  selectedAfter: string;

  constructor(label: string, before: LayoutSnapshot, after: LayoutSnapshot,
    selectedBefore: string, selectedAfter: string) {
    this.label = label;
    this.before = before;
    this.after = after;
    this.selectedBefore = selectedBefore;
    this.selectedAfter = selectedAfter;
  }
}

export class EditorViewState {
  plan: SpacePlan;
  selectedItemId: string;
  canUndo: boolean;
  canRedo: boolean;
  isDirty: boolean;
  isSaving: boolean;
  isDragging: boolean;
  conflicts: Conflict[];
  revision: number;

  constructor(plan: SpacePlan, selectedItemId: string, canUndo: boolean, canRedo: boolean,
    isDirty: boolean, isSaving: boolean, conflicts: Conflict[], revision: number,
    isDragging: boolean = false) {
    this.plan = plan;
    this.selectedItemId = selectedItemId;
    this.canUndo = canUndo;
    this.canRedo = canRedo;
    this.isDirty = isDirty;
    this.isSaving = isSaving;
    this.isDragging = isDragging;
    this.conflicts = conflicts;
    this.revision = revision;
  }

  static empty(): EditorViewState {
    return new EditorViewState(new SpacePlan(SpaceConstants.SCHEMA_VERSION, 'preview', '',
      'dorm', [], '', ''), '', false, false, false, false, [], 0);
  }
}

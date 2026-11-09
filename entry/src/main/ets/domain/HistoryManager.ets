import { HistoryEntry, SpaceConstants } from '../model/SpacePlan';

export class HistoryManager {
  private undoStack: HistoryEntry[] = [];
  private redoStack: HistoryEntry[] = [];

  private copy(entry: HistoryEntry): HistoryEntry {
    return new HistoryEntry(entry.label, entry.before.clone(), entry.after.clone(),
      entry.selectedBefore, entry.selectedAfter);
  }

  push(entry: HistoryEntry): void {
    this.undoStack.push(this.copy(entry));
    if (this.undoStack.length > SpaceConstants.HISTORY_LIMIT) {
      this.undoStack.shift();
    }
    this.redoStack = [];
  }

  undo(): HistoryEntry | undefined {
    const entry = this.undoStack.pop();
    if (entry === undefined) {
      return undefined;
    }
    this.redoStack.push(entry);
    return this.copy(entry);
  }

  redo(): HistoryEntry | undefined {
    const entry = this.redoStack.pop();
    if (entry === undefined) {
      return undefined;
    }
    this.undoStack.push(entry);
    return this.copy(entry);
  }

  canUndo(): boolean {
    return this.undoStack.length > 0;
  }

  canRedo(): boolean {
    return this.redoStack.length > 0;
  }

  clear(): void {
    this.undoStack = [];
    this.redoStack = [];
  }

  undoSize(): number {
    return this.undoStack.length;
  }

  redoSize(): number {
    return this.redoStack.length;
  }
}

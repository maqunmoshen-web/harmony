import { ConflictKind, PlanSummary, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Validation } from '../model/Validation';
import { LayoutValidator } from '../domain/LayoutValidator';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { PlanCodec } from './PlanCodec';
import { PlanStore } from './PlanStore';
import { Clock } from '../platform/Ids';

export class ReadWarning {
  planId: string;
  code: string;
  message: string;

  constructor(planId: string, code: string, message: string) {
    this.planId = planId;
    this.code = code;
    this.message = message;
  }
}

export class PlanListResult {
  plans: PlanSummary[];
  warnings: ReadWarning[];
  existingIds: string[];

  constructor(plans: PlanSummary[], warnings: ReadWarning[], existingIds: string[] = []) {
    this.plans = plans;
    this.warnings = warnings;
    this.existingIds = existingIds;
  }
}

export interface PlanRepositoryPort {
  list(): Promise<OperationResult<PlanListResult>>;
  load(planId: string): Promise<OperationResult<SpacePlan>>;
  save(plan: SpacePlan): Promise<OperationResult<SpacePlan>>;
}

export class PlanRepository implements PlanRepositoryPort {
  private store: PlanStore;
  private clock: Clock;
  private queue: Promise<void> = Promise.resolve();
  private sequence: number = 0;
  private pendingWarnings: ReadWarning[] = [];

  constructor(store: PlanStore, clock: Clock) {
    this.store = store;
    this.clock = clock;
  }

  private enqueue<T>(operation: () => Promise<OperationResult<T>>): Promise<OperationResult<T>> {
    const result = this.queue.then(operation);
    // A rejected operation must not poison the queue for every later command.
    this.queue = result.then(() => {}, () => {});
    return result;
  }

  list(): Promise<OperationResult<PlanListResult>> {
    return this.enqueue<PlanListResult>(() => this.listQueued());
  }

  load(planId: string): Promise<OperationResult<SpacePlan>> {
    return this.enqueue<SpacePlan>(async () => {
      if (!Validation.isValidPlanId(planId)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.PLAN_NOT_FOUND, '方案不存在');
      }
      try {
        const names = await this.store.listNames();
        return await this.recover(planId, names, this.pendingWarnings);
      } catch (error) {
        return OperationResult.failure<SpacePlan>(ErrorCode.READ_FAILED, '读取方案失败');
      }
    });
  }

  save(plan: SpacePlan): Promise<OperationResult<SpacePlan>> {
    // Capture before joining the queue: later caller edits cannot change the
    // transaction already requested. Encoding validates and copies every field.
    const captured = PlanCodec.encode(plan);
    return this.enqueue<SpacePlan>(async () => {
      if (!captured.ok || captured.value === undefined) {
        return OperationResult.failure<SpacePlan>(
          captured.error === undefined ? ErrorCode.CORRUPT_DATA : captured.error.code,
          captured.error === undefined ? '方案数据不合法' : captured.error.message);
      }
      const decoded = PlanCodec.decode(captured.value);
      if (!decoded.ok || decoded.value === undefined) {
        return decoded;
      }
      return await this.saveQueued(decoded.value);
    });
  }

  private async listQueued(): Promise<OperationResult<PlanListResult>> {
    let names: string[];
    try {
      names = await this.store.listNames();
    } catch (error) {
      return OperationResult.failure<PlanListResult>(ErrorCode.READ_FAILED, '无法读取方案目录');
    }
    const warnings = this.pendingWarnings;
    this.pendingWarnings = [];
    const existingIds: string[] = [];
    const readableIds: string[] = [];
    for (let i = 0; i < names.length; i++) {
      const match = /^([A-Za-z0-9_-]{1,64})(?:\.(json|bak)|\.[A-Za-z0-9_-]+\.(tmp|corrupt))$/.exec(names[i]);
      if (match === null) {
        continue;
      }
      const id = match[1];
      if (existingIds.indexOf(id) < 0) {
        existingIds.push(id);
      }
      if ((match[2] === 'json' || match[2] === 'bak') && readableIds.indexOf(id) < 0) {
        readableIds.push(id);
      }
    }
    existingIds.sort();
    readableIds.sort();
    const summaries: PlanSummary[] = [];
    for (let i = 0; i < readableIds.length; i++) {
      const id = readableIds[i];
      const recovered = await this.recover(id, names, warnings);
      if (!recovered.ok || recovered.value === undefined) {
        warnings.push(new ReadWarning(id,
          recovered.error === undefined ? ErrorCode.READ_FAILED : recovered.error.code,
          recovered.error === undefined ? '方案读取失败' : recovered.error.message));
        continue;
      }
      const plan = recovered.value;
      const template = TemplateCatalog.find(plan.templateId);
      if (template === undefined) {
        warnings.push(new ReadWarning(id, ErrorCode.CORRUPT_DATA, '方案引用了未知模板'));
        continue;
      }
      const conflicts = LayoutValidator.check(template, plan.items);
      let overlaps = 0;
      for (let c = 0; c < conflicts.length; c++) {
        if (conflicts[c].kind === ConflictKind.OVERLAP) {
          overlaps += 1;
        }
      }
      summaries.push(new PlanSummary(plan.clone(), conflicts.length, overlaps));
    }
    summaries.sort((a: PlanSummary, b: PlanSummary) => {
      const difference = Date.parse(b.plan.updatedAt) - Date.parse(a.plan.updatedAt);
      if (difference !== 0) {
        return difference;
      }
      return a.plan.id === b.plan.id ? 0 : (a.plan.id < b.plan.id ? -1 : 1);
    });
    return OperationResult.success(new PlanListResult(summaries, warnings, existingIds));
  }

  private async readPlan(name: string, planId: string): Promise<OperationResult<SpacePlan>> {
    let text: string;
    try {
      text = await this.store.readUtf8(name);
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.READ_FAILED, '无法读取方案文件');
    }
    const decoded = PlanCodec.decode(text);
    if (decoded.ok && decoded.value !== undefined && decoded.value.id !== planId) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件与方案 ID 不一致');
    }
    return decoded;
  }

  /** Must only be called from an already queued operation. */
  private async recover(planId: string, names: string[], warnings: ReadWarning[],
    cleanupBackup: boolean = true): Promise<OperationResult<SpacePlan>> {
    const main = `${planId}.json`;
    const backup = `${planId}.bak`;
    const hasMain = names.indexOf(main) >= 0;
    const hasBackup = names.indexOf(backup) >= 0;
    let current = OperationResult.failure<SpacePlan>(ErrorCode.PLAN_NOT_FOUND, '方案不存在');
    if (hasMain) {
      current = await this.readPlan(main, planId);
      if (current.ok) {
        if (hasBackup && cleanupBackup) {
          try {
            await this.store.removeIfExists(backup);
          } catch (error) {
            warnings.push(new ReadWarning(planId, 'BACKUP_CLEANUP_FAILED', '方案已读取，旧备份暂未清理'));
          }
        }
        return current;
      }
      // Unreadable is not missing or corrupt. A future version must never be
      // downgraded to an older backup or overwritten by an older application.
      if (current.error !== undefined && (current.error.code === ErrorCode.UNSUPPORTED_VERSION ||
        current.error.code === ErrorCode.READ_FAILED)) {
        return current;
      }
    }
    if (!hasBackup) {
      return current;
    }
    const previous = await this.readPlan(backup, planId);
    if (!previous.ok || previous.value === undefined) {
      return hasMain ? current : previous;
    }
    try {
      if (hasMain) {
        const corrupt = await this.uniqueName(planId, 'corrupt');
        await this.store.renameToAbsent(main, corrupt);
      }
      await this.store.renameToAbsent(backup, main);
      warnings.push(new ReadWarning(planId, 'RECOVERED_BACKUP', '已从上次提交的备份恢复方案'));
      return previous;
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '恢复方案失败，原始文件与备份已保留');
    }
  }

  private async uniqueName(planId: string, suffix: string): Promise<string> {
    const names = await this.store.listNames();
    let name = '';
    do {
      this.sequence += 1;
      name = `${planId}.${Date.now()}-${this.sequence}.${suffix}`;
    } while (names.indexOf(name) >= 0);
    return name;
  }

  private async removeTemporary(planId: string, name: string): Promise<void> {
    try {
      await this.store.removeIfExists(name);
    } catch (error) {
      this.pendingWarnings.push(new ReadWarning(planId, 'TEMP_CLEANUP_FAILED', '未提交的临时文件暂未清理'));
    }
  }

  private async saveQueued(candidate: SpacePlan): Promise<OperationResult<SpacePlan>> {
    const main = `${candidate.id}.json`;
    const backup = `${candidate.id}.bak`;
    let names: string[];
    try {
      names = await this.store.listNames();
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.READ_FAILED, '无法读取方案目录');
    }
    const hasExisting = names.indexOf(main) >= 0 || names.indexOf(backup) >= 0;
    let previous: SpacePlan | undefined = undefined;
    if (hasExisting) {
      const recovered = await this.recover(candidate.id, names, this.pendingWarnings, false);
      if (!recovered.ok || recovered.value === undefined) {
        return recovered;
      }
      previous = recovered.value;
      // Read cleanup is best effort. Before replacement it is mandatory:
      // renameToAbsent must never overwrite an existing backup.
      try {
        await this.store.removeIfExists(backup);
      } catch (error) {
        return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '旧备份无法清理，原方案未改变');
      }
      candidate.createdAt = previous.createdAt;
    }
    let now = '';
    try {
      now = this.clock.now();
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '无法生成保存时间');
    }
    if (!Validation.isValidIsoTime(now)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '保存时间无效');
    }
    candidate.updatedAt = new Date(Math.max(Date.parse(now), Date.parse(candidate.createdAt),
      Date.parse(candidate.updatedAt), previous === undefined ? 0 : Date.parse(previous.updatedAt))).toISOString();
    const encoded = PlanCodec.encode(candidate);
    if (!encoded.ok || encoded.value === undefined) {
      return OperationResult.failure<SpacePlan>(
        encoded.error === undefined ? ErrorCode.WRITE_FAILED : encoded.error.code,
        encoded.error === undefined ? '方案序列化失败' : encoded.error.message);
    }
    let temporary = '';
    let movedPrevious = false;
    try {
      temporary = await this.uniqueName(candidate.id, 'tmp');
      await this.store.writeNewUtf8AndFlush(temporary, encoded.value);
      const verificationText = await this.store.readUtf8(temporary);
      const verification = PlanCodec.decode(verificationText);
      if (!verification.ok || verification.value === undefined || verificationText !== encoded.value ||
        verification.value.id !== candidate.id) {
        throw new Error('Temporary file verification failed');
      }
      if (previous !== undefined) {
        await this.store.renameToAbsent(main, backup);
        movedPrevious = true;
      }
      // The only commit point. Later cleanup cannot turn success into failure.
      await this.store.renameToAbsent(temporary, main);
    } catch (error) {
      if (movedPrevious) {
        try {
          await this.store.renameToAbsent(backup, main);
        } catch (rollbackError) {
          this.pendingWarnings.push(new ReadWarning(candidate.id, 'RECOVERY_PENDING', '保存未提交，将在下次读取时恢复旧备份'));
        }
      }
      if (temporary.length > 0) {
        await this.removeTemporary(candidate.id, temporary);
      }
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '方案写入失败，请重试');
    }
    try {
      await this.store.removeIfExists(backup);
    } catch (error) {
      this.pendingWarnings.push(new ReadWarning(candidate.id, 'BACKUP_CLEANUP_FAILED', '方案已保存，旧备份暂未清理'));
    }
    return OperationResult.success(candidate.clone());
  }
}

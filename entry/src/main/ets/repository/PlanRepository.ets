import { ConflictKind, PlanSummary, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Validation } from '../model/Validation';
import { LayoutValidator } from '../domain/LayoutValidator';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { PlanCodec } from './PlanCodec';
import { PlanStore } from './PlanStore';
import { Clock } from '../platform/Ids';

export class PlanListResult {
  plans: PlanSummary[];
  warnings: number;
  existingIds: string[];

  constructor(plans: PlanSummary[], warnings: number, existingIds: string[] = []) {
    this.plans = plans;
    this.warnings = warnings;
    this.existingIds = existingIds;
  }
}

export class PlanRepository {
  private store: PlanStore;
  private clock: Clock;

  constructor(store: PlanStore, clock: Clock) {
    this.store = store;
    this.clock = clock;
  }

  async list(): Promise<OperationResult<PlanListResult>> {
    let names: string[] = [];
    try {
      names = await this.store.listNames();
    } catch (error) {
      return OperationResult.failure<PlanListResult>(ErrorCode.READ_FAILED, '无法读取方案目录');
    }

    const summaries: PlanSummary[] = [];
    const existingIds: string[] = [];
    let warnings = 0;
    for (let i = 0; i < names.length; i++) {
      const fileName = names[i];
      if (!fileName.endsWith('.json')) {
        continue;
      }
      const planId = fileName.substring(0, fileName.length - 5);
      if (!Validation.isValidPlanId(planId)) {
        warnings += 1;
        continue;
      }
      existingIds.push(planId);
      try {
        const text = await this.store.read(fileName);
        const decoded = PlanCodec.decode(text);
        if (!decoded.ok || decoded.value === undefined || decoded.value.id !== planId) {
          warnings += 1;
          continue;
        }
        const plan = decoded.value;
        const template = TemplateCatalog.find(plan.templateId);
        if (template === undefined) {
          warnings += 1;
          continue;
        }
        const conflicts = LayoutValidator.check(template, plan.items);
        let overlaps = 0;
        for (let c = 0; c < conflicts.length; c++) {
          if (conflicts[c].kind === ConflictKind.OVERLAP) {
            overlaps += 1;
          }
        }
        summaries.push(new PlanSummary(plan, conflicts.length, overlaps));
      } catch (error) {
        warnings += 1;
      }
    }

    summaries.sort((a: PlanSummary, b: PlanSummary) => {
      const left = Date.parse(a.plan.updatedAt);
      const right = Date.parse(b.plan.updatedAt);
      if (left === right) {
        return a.plan.id < b.plan.id ? -1 : 1;
      }
      return right - left;
    });
    return OperationResult.success(new PlanListResult(summaries, warnings, existingIds));
  }

  async load(planId: string): Promise<OperationResult<SpacePlan>> {
    if (!Validation.isValidPlanId(planId)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.PLAN_NOT_FOUND, '方案不存在');
    }
    const fileName = `${planId}.json`;
    try {
      if (!(await this.store.exists(fileName))) {
        return OperationResult.failure<SpacePlan>(ErrorCode.PLAN_NOT_FOUND, '方案不存在');
      }
      const text = await this.store.read(fileName);
      const decoded = PlanCodec.decode(text);
      if (!decoded.ok || decoded.value === undefined) {
        return decoded;
      }
      if (decoded.value.id !== planId) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件与方案 ID 不一致');
      }
      return decoded;
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.READ_FAILED, '读取方案失败');
    }
  }

  async save(plan: SpacePlan): Promise<OperationResult<SpacePlan>> {
    if (!Validation.isValidPlanId(plan.id)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案 ID 不合法');
    }
    const candidate = plan.clone();
    candidate.name = Validation.normalizeName(candidate.name);
    let now = '';
    try {
      now = this.clock.now();
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '无法生成保存时间');
    }
    if (!Validation.isValidIsoTime(candidate.createdAt) || !Validation.isValidIsoTime(candidate.updatedAt)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案时间无效');
    }
    if (!Validation.isValidIsoTime(now)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '保存时间无效');
    }
    candidate.updatedAt = new Date(Math.max(Date.parse(now), Date.parse(candidate.createdAt),
      Date.parse(candidate.updatedAt))).toISOString();
    try {
      if (await this.store.exists(`${candidate.id}.json`)) {
        const previous = await this.load(candidate.id);
        if (!previous.ok || previous.value === undefined) {
          return OperationResult.failure<SpacePlan>(
            previous.error === undefined ? ErrorCode.WRITE_FAILED : previous.error.code,
            previous.error === undefined ? '无法确认原方案数据' : previous.error.message);
        }
        candidate.updatedAt = new Date(Math.max(Date.parse(candidate.updatedAt),
          Date.parse(previous.value.updatedAt))).toISOString();
      }
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '无法确认原方案数据');
    }
    const encoded = PlanCodec.encode(candidate);
    if (!encoded.ok || encoded.value === undefined) {
      return OperationResult.failure<SpacePlan>(
        encoded.error === undefined ? ErrorCode.WRITE_FAILED : encoded.error.code,
        encoded.error === undefined ? '方案序列化失败' : encoded.error.message);
    }
    try {
      await this.store.write(`${candidate.id}.json`, encoded.value);
      return OperationResult.success(candidate);
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.WRITE_FAILED, '方案写入失败');
    }
  }
}

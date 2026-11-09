import { PlacedItem, SpaceConstants, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Validation } from '../model/Validation';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { ItemCatalog } from '../catalog/ItemCatalog';

export class PlanCodec {
  static encode(plan: SpacePlan): OperationResult<string> {
    if (!Validation.isValidPlanId(plan.id)) {
      return OperationResult.failure<string>(ErrorCode.CORRUPT_DATA, '方案 ID 不合法');
    }
    if (!Validation.isValidName(plan.name)) {
      return OperationResult.failure<string>(ErrorCode.INVALID_NAME, '名称需为 1～30 个字符');
    }
    if (plan.schemaVersion !== SpaceConstants.SCHEMA_VERSION) {
      return OperationResult.failure<string>(ErrorCode.UNSUPPORTED_VERSION, '方案版本不受支持');
    }
    try {
      return OperationResult.success(JSON.stringify(plan));
    } catch (error) {
      return OperationResult.failure<string>(ErrorCode.WRITE_FAILED, '方案序列化失败');
    }
  }

  static decode(text: string): OperationResult<SpacePlan> {
    let raw: SpacePlan;
    try {
      raw = JSON.parse(text) as SpacePlan;
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件不是有效的 JSON');
    }
    if (raw === null) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件内容为空');
    }
    if (typeof raw.schemaVersion !== 'number') {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '缺少格式版本');
    }
    if (raw.schemaVersion !== SpaceConstants.SCHEMA_VERSION) {
      return OperationResult.failure<SpacePlan>(ErrorCode.UNSUPPORTED_VERSION, '方案版本不受支持');
    }
    if (typeof raw.id !== 'string' || !Validation.isValidPlanId(raw.id)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案 ID 不合法');
    }
    if (typeof raw.name !== 'string' || !Validation.isValidName(raw.name)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案名称不合法');
    }
    if (typeof raw.templateId !== 'string' || TemplateCatalog.find(raw.templateId) === undefined) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案引用了未知模板');
    }
    if (typeof raw.createdAt !== 'string' || !Validation.isValidIsoTime(raw.createdAt) ||
      typeof raw.updatedAt !== 'string' || !Validation.isValidIsoTime(raw.updatedAt)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '时间字段不合法');
    }
    if (Date.parse(raw.createdAt) > Date.parse(raw.updatedAt)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '创建时间晚于更新时间');
    }
    if (!Array.isArray(raw.items)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件列表缺失');
    }

    const items: PlacedItem[] = [];
    const seenIds: string[] = [];
    for (let i = 0; i < raw.items.length; i++) {
      const source = raw.items[i];
      if (source === null || typeof source.id !== 'string' || source.id.length === 0) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件缺少 ID');
      }
      if (seenIds.indexOf(source.id) >= 0) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件 ID 重复');
      }
      if (typeof source.typeId !== 'string' || ItemCatalog.find(source.typeId) === undefined) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件引用了未知类型');
      }
      if (!Validation.isFiniteNumber(source.x) || !Validation.isFiniteNumber(source.y)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件坐标无效');
      }
      if (!Validation.isFiniteNumber(source.baseWidth) || source.baseWidth <= 0 ||
        !Validation.isFiniteNumber(source.baseHeight) || source.baseHeight <= 0) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件尺寸无效');
      }
      if (!Validation.isValidScale(source.scale) || !Validation.isValidRotation(source.rotation)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件变换无效');
      }
      seenIds.push(source.id);
      items.push(new PlacedItem(source.id, source.typeId, source.x, source.y, source.baseWidth,
        source.baseHeight, source.scale, source.rotation));
    }

    const plan = new SpacePlan(raw.schemaVersion, raw.id, raw.name, raw.templateId, items,
      raw.createdAt, raw.updatedAt);
    return OperationResult.success(plan);
  }
}

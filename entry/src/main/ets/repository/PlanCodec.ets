import { PlacedItem, SpaceConstants, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { Validation } from '../model/Validation';
import { TemplateCatalog } from '../catalog/TemplateCatalog';
import { ItemCatalog } from '../catalog/ItemCatalog';

/** JSON fields are untrusted until validate has checked every value. */
interface ItemData {
  id: string;
  typeId: string;
  x: number;
  y: number;
  baseWidth: number;
  baseHeight: number;
  scale: number;
  rotation: number;
}

interface PlanData {
  schemaVersion: number;
  id: string;
  name: string;
  templateId: string;
  items: ItemData[];
  createdAt: string;
  updatedAt: string;
}

export class PlanCodec {
  static encode(plan: SpacePlan): OperationResult<string> {
    if (plan === null || typeof plan !== 'object' || Array.isArray(plan)) {
      return OperationResult.failure<string>(ErrorCode.CORRUPT_DATA, '方案数据不是对象');
    }
    // Build the input record explicitly. ArkTS does not allow the structural
    // SpacePlan -> PlanData assignment, and no caller-owned methods or extra
    // fields should be carried across the serialization boundary.
    const data: PlanData = {
      schemaVersion: plan.schemaVersion,
      id: plan.id,
      name: plan.name,
      templateId: plan.templateId,
      createdAt: plan.createdAt,
      updatedAt: plan.updatedAt,
      items: []
    };
    if (typeof data.schemaVersion === 'number' && data.schemaVersion !== SpaceConstants.SCHEMA_VERSION) {
      return OperationResult.failure<string>(ErrorCode.UNSUPPORTED_VERSION, '方案版本不受支持');
    }
    if (!Array.isArray(plan.items)) {
      return OperationResult.failure<string>(ErrorCode.CORRUPT_DATA, '物件列表缺失');
    }
    for (let i = 0; i < plan.items.length; i++) {
      const item = plan.items[i];
      if (item === null || typeof item !== 'object' || Array.isArray(item)) {
        return OperationResult.failure<string>(ErrorCode.CORRUPT_DATA, '物件数据不是对象');
      }
      const itemData: ItemData = {
        id: item.id,
        typeId: item.typeId,
        x: item.x,
        y: item.y,
        baseWidth: item.baseWidth,
        baseHeight: item.baseHeight,
        scale: item.scale,
        rotation: item.rotation
      };
      data.items.push(itemData);
    }
    const checked = PlanCodec.validate(data);
    if (!checked.ok || checked.value === undefined) {
      const error = checked.error;
      const nameInvalid = plan !== null && typeof plan === 'object' &&
        plan.schemaVersion === SpaceConstants.SCHEMA_VERSION &&
        (typeof plan.name !== 'string' || !Validation.isValidName(plan.name));
      return OperationResult.failure<string>(nameInvalid ? ErrorCode.INVALID_NAME :
        (error === undefined ? ErrorCode.CORRUPT_DATA : error.code),
        error === undefined ? '方案数据不合法' : error.message);
    }
    try {
      // Only validated, documented fields are written, including for callers
      // that attach extra properties to a domain object.
      return OperationResult.success(JSON.stringify(checked.value));
    } catch (error) {
      return OperationResult.failure<string>(ErrorCode.WRITE_FAILED, '方案序列化失败');
    }
  }

  static decode(text: string): OperationResult<SpacePlan> {
    let raw: PlanData;
    try {
      raw = JSON.parse(text) as PlanData;
    } catch (error) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件不是有效的 JSON');
    }
    return PlanCodec.validate(raw);
  }

  private static validate(raw: PlanData): OperationResult<SpacePlan> {
    if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '文件内容不是方案对象');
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
    if (typeof raw.templateId !== 'string') {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '方案引用了未知模板');
    }
    const template = TemplateCatalog.find(raw.templateId);
    if (template === undefined) {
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
      if (source === null || typeof source !== 'object' || Array.isArray(source) ||
        typeof source.id !== 'string' || !Validation.isValidPlanId(source.id)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件缺少 ID');
      }
      if (seenIds.indexOf(source.id) >= 0) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件 ID 重复');
      }
      if (typeof source.typeId !== 'string' || ItemCatalog.find(source.typeId) === undefined) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件引用了未知类型');
      }
      if (!Validation.isFiniteNumber(source.x) || !Validation.isFiniteNumber(source.y) ||
        source.x < 0 || source.x > template.width || source.y < 0 || source.y > template.height) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件坐标无效');
      }
      if (!Validation.isFiniteNumber(source.baseWidth) || source.baseWidth <= 0 ||
        !Validation.isFiniteNumber(source.baseHeight) || source.baseHeight <= 0) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件尺寸无效');
      }
      if (!Validation.isValidScale(source.scale) || !Validation.isValidRotation(source.rotation)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件变换无效');
      }
      if (!Validation.isFiniteNumber(source.baseWidth * source.scale) ||
        !Validation.isFiniteNumber(source.baseHeight * source.scale)) {
        return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '物件占地尺寸溢出');
      }
      seenIds.push(source.id);
      items.push(new PlacedItem(source.id, source.typeId, source.x, source.y, source.baseWidth,
        source.baseHeight, source.scale, source.rotation));
    }

    const plan = new SpacePlan(raw.schemaVersion, raw.id, Validation.normalizeName(raw.name), raw.templateId, items,
      raw.createdAt, raw.updatedAt);
    return OperationResult.success(plan);
  }
}

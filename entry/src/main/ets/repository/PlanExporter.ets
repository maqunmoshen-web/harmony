/**
 * 方案导出与导入：把一份方案变成可以粘贴分享的纯文本，并在导入时重新做完整性校验。
 * 文本结构为一行头部加一行 JSON 正文：
 *   SPACE-PLAN/1 <8 位 FNV-1a 校验和>
 *   {"schemaVersion":1,...}
 * 头部承担三件事：识别这是本应用的导出文本、拒绝更高版本的文本、发现粘贴过程中被截断的文本。
 * 只依赖 repository/PlanCodec，不直接读写文件，便于单测与后续接入分享面板。
 */
import { PlacedItem, SpaceConstants, SpacePlan } from '../model/SpacePlan';
import { ErrorCode, OperationResult } from '../model/Errors';
import { PlanCodec } from './PlanCodec';

export class PlanExportFormat {
  static readonly PREFIX: string = 'SPACE-PLAN';
  static readonly VERSION: number = 1;
  static readonly LINE_BREAK: string = '\n';
  static readonly ID_MAX: number = 64;
  static readonly COPY_SUFFIX_LIMIT: number = 99;
}

export class PlanExporter {
  /** 编码成功后才添加头部；编码失败原样返回错误，不产生半成品文本。 */
  static export(plan: SpacePlan): OperationResult<string> {
    const encoded = PlanCodec.encode(plan);
    if (!encoded.ok || encoded.value === undefined) {
      const code = encoded.error === undefined ? ErrorCode.CORRUPT_DATA : encoded.error.code;
      const message = encoded.error === undefined ? '方案无法编码' : encoded.error.message;
      return OperationResult.failure<string>(code, message);
    }
    const body = encoded.value;
    const header = PlanExportFormat.PREFIX + '/' + PlanExportFormat.VERSION + ' ' +
      PlanExporter.checksum(body);
    return OperationResult.success(header + PlanExportFormat.LINE_BREAK + body);
  }

  /**
   * 解析导出文本。takenIds 为当前已存在的方案 ID，用于避免导入后与旧方案同名冲突：
   * 冲突时追加 -c1、-c2 … 直到可用，仍超过长度上限则直接判为不合法。
   */
  static import(text: string, takenIds: string[]): OperationResult<SpacePlan> {
    if (typeof text !== 'string' || text.length === 0) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '导入内容为空');
    }
    const breakAt = text.indexOf(PlanExportFormat.LINE_BREAK);
    if (breakAt <= 0) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '导入内容缺少头部');
    }
    const header = text.substring(0, breakAt).trim();
    const body = text.substring(breakAt + PlanExportFormat.LINE_BREAK.length);
    const parts = header.split(' ');
    if (parts.length !== 2) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '导入内容的头部格式不正确');
    }
    const tag = parts[0].split('/');
    if (tag.length !== 2 || tag[0] !== PlanExportFormat.PREFIX) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '不是本应用的方案导出文本');
    }
    const version = Number(tag[1]);
    if (!Number.isFinite(version) || version < 1) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA, '导出文本版本号无效');
    }
    if (version > PlanExportFormat.VERSION) {
      return OperationResult.failure<SpacePlan>(ErrorCode.UNSUPPORTED_VERSION,
        '导出文本来自更新的版本，请升级应用后再导入');
    }
    if (parts[1].toLowerCase() !== PlanExporter.checksum(body)) {
      return OperationResult.failure<SpacePlan>(ErrorCode.CORRUPT_DATA,
        '校验和不一致，文本可能在复制过程中被截断或改动');
    }

    const decoded = PlanCodec.decode(body);
    if (!decoded.ok || decoded.value === undefined) {
      const code = decoded.error === undefined ? ErrorCode.CORRUPT_DATA : decoded.error.code;
      const message = decoded.error === undefined ? '方案数据不合法' : decoded.error.message;
      return OperationResult.failure<SpacePlan>(code, message);
    }
    const plan = decoded.value;
    plan.schemaVersion = SpaceConstants.SCHEMA_VERSION;
    plan.id = PlanExporter.uniqueId(plan.id, takenIds);
    return OperationResult.success(plan);
  }

  /** FNV-1a 32 位，取 8 位小写十六进制；只用于发现文本被改动，不做安全用途。 */
  static checksum(text: string): string {
    let hash = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      hash = hash ^ text.charCodeAt(i);
      hash = Math.imul(hash, 0x01000193) >>> 0;
    }
    let hex = (hash >>> 0).toString(16);
    while (hex.length < 8) {
      hex = '0' + hex;
    }
    return hex;
  }

  private static uniqueId(base: string, takenIds: string[]): string {
    if (takenIds.indexOf(base) < 0 && base.length <= PlanExportFormat.ID_MAX) {
      return base;
    }
    for (let n = 1; n <= PlanExportFormat.COPY_SUFFIX_LIMIT; n++) {
      const suffix = '-c' + n;
      const room = PlanExportFormat.ID_MAX - suffix.length;
      const head = base.length > room ? base.substring(0, room) : base;
      const candidate = head + suffix;
      if (takenIds.indexOf(candidate) < 0) {
        return candidate;
      }
    }
    return 'plan-imported';
  }
}

/**
 * 布局质量评估：把已有的几何与冲突结果整理成可读的体检结论。
 * 只读取输入，不修改方案，也不依赖 ArkUI 或设备能力，因此可以在宿主环境直接单测。
 * 依赖：domain/Geometry 的物件占地矩形与模板矩形；model 的冲突类型。
 */
import { Conflict, ConflictKind, PlacedItem, SpaceTemplate } from '../model/SpacePlan';
import { Geometry, Rect } from './Geometry';

/** 评估阈值集中定义，改动时需同步 docs/技术设计 与 tests/layout-advisor.test.mjs。 */
export class AdvisorThresholds {
  /** 低于该覆盖率说明空间太空，布局缺少内容。 */
  static readonly COVER_MIN: number = 0.10;
  /** 高于该覆盖率说明空间被塞满，实际使用会很难受。 */
  static readonly COVER_MAX: number = 0.65;
  /** 两个物件之间小于该逻辑距离视为过近。 */
  static readonly TIGHT_GAP: number = 12;
  /** 物件边缘距模板边界小于该距离视为贴边。 */
  static readonly EDGE_MARGIN: number = 10;
  /** 过近物件对达到该数量即计入扣分。 */
  static readonly CROWD_WARN: number = 4;
}

/** 等级常量，避免页面里散落字符串字面量。 */
export class AdvisorLevel {
  static readonly GOOD: string = 'GOOD';
  static readonly WARNING: string = 'WARNING';
  static readonly CRITICAL: string = 'CRITICAL';
}

/** 一次评估得到的量化指标。 */
export class LayoutMetrics {
  itemCount: number;
  coveredRatio: number;
  outOfBoundsCount: number;
  overlapCount: number;
  edgeCount: number;
  tightPairCount: number;

  constructor(itemCount: number, coveredRatio: number, outOfBoundsCount: number,
    overlapCount: number, edgeCount: number, tightPairCount: number) {
    this.itemCount = itemCount;
    this.coveredRatio = coveredRatio;
    this.outOfBoundsCount = outOfBoundsCount;
    this.overlapCount = overlapCount;
    this.edgeCount = edgeCount;
    this.tightPairCount = tightPairCount;
  }
}

/** 评估结论：分数、等级与面向用户的中文建议，建议按严重程度排序。 */
export class LayoutAdvice {
  score: number;
  level: string;
  messages: string[];
  metrics: LayoutMetrics;

  constructor(score: number, level: string, messages: string[], metrics: LayoutMetrics) {
    this.score = score;
    this.level = level;
    this.messages = messages;
    this.metrics = metrics;
  }

  /** 等级由分数决定，便于页面只做一次判断。 */
  static levelOf(score: number): string {
    if (score >= 80) {
      return AdvisorLevel.GOOD;
    }
    if (score >= 60) {
      return AdvisorLevel.WARNING;
    }
    return AdvisorLevel.CRITICAL;
  }
}

export class LayoutAdvisor {
  /** 统计覆盖率、冲突数量、贴边数量与过近物件对。 */
  static metrics(template: SpaceTemplate, items: PlacedItem[]): LayoutMetrics {
    const templateArea = LayoutAdvisor.templateArea(template);
    const rects: Rect[] = [];
    let coveredArea = 0;
    let edgeCount = 0;

    for (let i = 0; i < items.length; i++) {
      const rect = Geometry.itemRect(items[i]);
      rects.push(rect);
      coveredArea += rect.width * rect.height;
      if (LayoutAdvisor.touchesEdge(rect, template)) {
        edgeCount += 1;
      }
    }

    // 总占地上限是模板面积：多个物件重叠时不能把覆盖率算成大于 1。
    let coveredRatio = 0;
    if (templateArea > 0) {
      coveredRatio = Math.min(coveredArea / templateArea, 1);
    }

    let tightPairCount = 0;
    for (let i = 0; i < rects.length; i++) {
      for (let j = i + 1; j < rects.length; j++) {
        if (Geometry.overlapArea(rects[i], rects[j]) > 0) {
          // 重叠已由 LayoutValidator 单独报告，这里只统计"挨得太近但不重叠"。
          continue;
        }
        if (LayoutAdvisor.gap(rects[i], rects[j]) < AdvisorThresholds.TIGHT_GAP) {
          tightPairCount += 1;
        }
      }
    }

    return new LayoutMetrics(items.length, coveredRatio, 0, 0, edgeCount, tightPairCount);
  }

  /** 在指标基础上叠加冲突数量，给出分数与建议。conflicts 由调用方传入，
   * 保证与画布上显示的提示来自同一份校验结果。 */
  static evaluate(template: SpaceTemplate, items: PlacedItem[],
    conflicts: Conflict[]): LayoutAdvice {
    const metrics = LayoutAdvisor.metrics(template, items);
    let outOfBounds = 0;
    let overlap = 0;
    for (let i = 0; i < conflicts.length; i++) {
      if (conflicts[i].kind === ConflictKind.OUT_OF_BOUNDS) {
        outOfBounds += 1;
      } else if (conflicts[i].kind === ConflictKind.OVERLAP) {
        overlap += 1;
      }
    }
    metrics.outOfBoundsCount = outOfBounds;
    metrics.overlapCount = overlap;

    const messages: string[] = [];
    // 先扣越界和重叠：这两类问题会让方案实际不可用。
    let score = 100;
    if (outOfBounds > 0) {
      score -= 12 * outOfBounds;
      messages.push('有 ' + outOfBounds + ' 个物件超出空间边界，边缘会被裁掉。');
    }
    if (overlap > 0) {
      score -= 8 * overlap;
      messages.push('有 ' + overlap + ' 组物件明显重叠，建议留出使用间距。');
    }
    if (metrics.tightPairCount >= AdvisorThresholds.CROWD_WARN) {
      score -= 6;
      messages.push('有 ' + metrics.tightPairCount + ' 组物件挨得过近，通行会不方便。');
    }
    if (metrics.itemCount === 0) {
      score = 0;
      messages.push('还没有摆放物件，先从物件库里挑一件开始吧。');
    } else if (metrics.coveredRatio < AdvisorThresholds.COVER_MIN) {
      score -= 8;
      messages.push('空间还很空，可以再补充一些家具。');
    } else if (metrics.coveredRatio > AdvisorThresholds.COVER_MAX) {
      score -= 6;
      messages.push('空间塞得比较满，建议留出活动区域。');
    } else if (metrics.edgeCount === 0) {
      score -= 4;
      messages.push('物件都悬在中间，靠墙摆放通常更实用。');
    }

    score = Math.max(0, Math.min(100, Math.round(score)));
    if (messages.length === 0) {
      messages.push('布局指标良好，可以继续微调细节。');
    }
    return new LayoutAdvice(score, LayoutAdvice.levelOf(score), messages, metrics);
  }

  /** 覆盖率是否落在可接受区间，供保存前提示使用。 */
  static isCoverageAcceptable(metrics: LayoutMetrics): boolean {
    return metrics.coveredRatio >= AdvisorThresholds.COVER_MIN &&
      metrics.coveredRatio <= AdvisorThresholds.COVER_MAX;
  }

  /** 模板面积为 0 时不做除法，避免出现 NaN 覆盖率。 */
  private static templateArea(template: SpaceTemplate): number {
    const width = template.width;
    const height = template.height;
    if (!(width > 0) || !(height > 0)) {
      return 0;
    }
    return width * height;
  }

  private static touchesEdge(rect: Rect, template: SpaceTemplate): boolean {
    const margin = AdvisorThresholds.EDGE_MARGIN;
    return rect.x <= margin || rect.y <= margin ||
      rect.right >= template.width - margin || rect.bottom >= template.height - margin;
  }

  /** 两个不重叠矩形之间的最短间距。 */
  private static gap(a: Rect, b: Rect): number {
    const dx = Math.max(0, Math.max(a.x - b.right, b.x - a.right));
    const dy = Math.max(0, Math.max(a.y - b.bottom, b.y - a.bottom));
    if (dx === 0) {
      return dy;
    }
    if (dy === 0) {
      return dx;
    }
    return Math.sqrt(dx * dx + dy * dy);
  }
}

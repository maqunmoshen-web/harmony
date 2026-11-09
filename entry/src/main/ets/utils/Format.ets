export class Formatter {
  static pad(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  static relativeTime(iso: string): string {
    const timestamp = Date.parse(iso);
    if (!(timestamp > 0)) {
      return '刚刚';
    }
    const delta = Date.now() - timestamp;
    if (delta < 60 * 1000) {
      return '刚刚';
    }
    if (delta < 60 * 60 * 1000) {
      return `${Math.floor(delta / 60000)} 分钟前`;
    }
    if (delta < 24 * 60 * 60 * 1000) {
      return `${Math.floor(delta / 3600000)} 小时前`;
    }
    if (delta < 7 * 24 * 60 * 60 * 1000) {
      return `${Math.floor(delta / 86400000)} 天前`;
    }
    const date = new Date(timestamp);
    return `${date.getMonth() + 1} 月 ${date.getDate()} 日`;
  }

  static dateTime(iso: string): string {
    const timestamp = Date.parse(iso);
    if (!(timestamp > 0)) {
      return '';
    }
    const date = new Date(timestamp);
    return `${date.getFullYear()}.${Formatter.pad(date.getMonth() + 1)}.${Formatter.pad(date.getDate())}`;
  }

  static suggestedName(templateName: string, existing: number): string {
    return `${templateName}方案 ${existing + 1}`;
  }

  static percent(scale: number): string {
    return `${Math.round(scale * 100)}%`;
  }
}

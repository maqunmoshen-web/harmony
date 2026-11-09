/** Runtime validation shared by the codec, editor and pages. */
export class Validation {
  static isFiniteNumber(value: number): boolean {
    return value === value && value !== Number.POSITIVE_INFINITY && value !== Number.NEGATIVE_INFINITY;
  }

  static isValidScale(scale: number): boolean {
    return Validation.isFiniteNumber(scale) && scale >= 0.5 && scale <= 2.0;
  }

  static isValidRotation(rotation: number): boolean {
    return rotation === 0 || rotation === 90 || rotation === 180 || rotation === 270;
  }

  static normalizeName(name: string): string {
    return name.trim();
  }

  /** Unicode code points, not UTF-16 code units. */
  static codePointLength(text: string): number {
    let count = 0;
    let index = 0;
    while (index < text.length) {
      const code = text.charCodeAt(index);
      if (code >= 0xD800 && code <= 0xDBFF && index + 1 < text.length) {
        const next = text.charCodeAt(index + 1);
        if (next >= 0xDC00 && next <= 0xDFFF) {
          index += 2;
          count += 1;
          continue;
        }
      }
      index += 1;
      count += 1;
    }
    return count;
  }

  static isValidName(name: string): boolean {
    const trimmed = Validation.normalizeName(name);
    const length = Validation.codePointLength(trimmed);
    return length >= 1 && length <= 30;
  }

  static isValidPlanId(id: string): boolean {
    if (id.length < 1 || id.length > 64) {
      return false;
    }
    for (let i = 0; i < id.length; i++) {
      const ch = id.charAt(i);
      const code = id.charCodeAt(i);
      const isDigit = code >= 48 && code <= 57;
      const isUpper = code >= 65 && code <= 90;
      const isLower = code >= 97 && code <= 122;
      const isDash = ch === '-' || ch === '_';
      if (!isDigit && !isUpper && !isLower && !isDash) {
        return false;
      }
    }
    return true;
  }

  static isValidIsoTime(value: string): boolean {
    if (value.length < 10) {
      return false;
    }
    const timestamp = Date.parse(value);
    return Validation.isFiniteNumber(timestamp);
  }
}

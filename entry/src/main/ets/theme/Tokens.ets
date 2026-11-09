/**
 * Design tokens for Space Studio.
 * One warm-paper palette, one sage accent, restrained hairlines and a small
 * motion vocabulary — the whole visual language lives here.
 */
export class AppColors {
  static readonly bg: string = '#F4F2EC';
  static readonly bgDeep: string = '#EDEAE1';
  static readonly surface: string = '#FBFAF6';
  static readonly surfaceRaised: string = '#FFFFFF';
  static readonly ink: string = '#24261F';
  static readonly inkSoft: string = '#5E6157';
  static readonly inkFaint: string = '#92958A';
  static readonly line: string = '#E1DCD0';
  static readonly lineStrong: string = '#CFC9BA';
  static readonly accent: string = '#5C7F65';
  static readonly accentDeep: string = '#3F5D48';
  static readonly accentSoft: string = '#E6EDE4';
  static readonly accentWash: string = '#F0F4EE';
  static readonly warning: string = '#B06A3F';
  static readonly warningSoft: string = '#F6E9DE';
  static readonly danger: string = '#A94F42';
  static readonly dangerSoft: string = '#F6E3DF';
  static readonly shadow: string = '#1A24261F';
  static readonly scrim: string = '#6624261F';
  static readonly white: string = '#FFFFFF';
  static readonly transparent: string = '#00000000';
}

export class AppText {
  static readonly hero: number = 34;
  static readonly display: number = 28;
  static readonly title: number = 22;
  static readonly headline: number = 18;
  static readonly body: number = 14;
  static readonly small: number = 12;
  static readonly micro: number = 10;
  static readonly eyebrow: number = 10;
}

export class AppSpace {
  static readonly xxs: number = 4;
  static readonly xs: number = 8;
  static readonly sm: number = 12;
  static readonly md: number = 16;
  static readonly lg: number = 24;
  static readonly xl: number = 32;
  static readonly xxl: number = 44;
  static readonly page: number = 24;
}

export class AppRadius {
  static readonly sm: number = 10;
  static readonly md: number = 16;
  static readonly lg: number = 22;
  static readonly xl: number = 28;
  static readonly pill: number = 999;
}

export class AppMotion {
  static readonly instant: number = 100;
  static readonly fast: number = 150;
  static readonly base: number = 240;
  static readonly slow: number = 380;
  static readonly stagger: number = 55;
}

/** Canvas drawing palette kept apart from UI chrome colours. */
export class SceneColors {
  static readonly roomFill: string = '#FCFAF4';
  static readonly roomWall: string = '#2C2E26';
  static readonly grid: string = '#E8E3D8';
  static readonly door: string = '#F4F2EC';
  static readonly doorArc: string = '#B9B3A5';
  static readonly bed: string = '#DCCBAB';
  static readonly bedDetail: string = '#C9B492';
  static readonly desk: string = '#CBB99D';
  static readonly deskDetail: string = '#B5A184';
  static readonly chair: string = '#AEBBA9';
  static readonly chairDetail: string = '#8FA28C';
  static readonly cabinet: string = '#BCC3B7';
  static readonly cabinetDetail: string = '#9FA99A';
  static readonly display: string = '#D8C9B5';
  static readonly displayDetail: string = '#BCA98F';
  static readonly plant: string = '#7F9C81';
  static readonly plantDetail: string = '#5F7C63';
  static readonly pot: string = '#C9A98A';
  static readonly selection: string = '#5C7F65';
  static readonly conflict: string = '#B4513F';
  static readonly conflictSoft: string = '#F3DDD7';
  static readonly ink: string = '#2C2E26';
}

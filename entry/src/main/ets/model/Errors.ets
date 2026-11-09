export class ErrorCode {
  static readonly UNKNOWN_TEMPLATE: string = 'UNKNOWN_TEMPLATE';
  static readonly UNKNOWN_ITEM_TYPE: string = 'UNKNOWN_ITEM_TYPE';
  static readonly ITEM_NOT_FOUND: string = 'ITEM_NOT_FOUND';
  static readonly INVALID_TRANSFORM: string = 'INVALID_TRANSFORM';
  static readonly INVALID_NAME: string = 'INVALID_NAME';
  static readonly PLAN_NOT_FOUND: string = 'PLAN_NOT_FOUND';
  static readonly CORRUPT_DATA: string = 'CORRUPT_DATA';
  static readonly UNSUPPORTED_VERSION: string = 'UNSUPPORTED_VERSION';
  static readonly READ_FAILED: string = 'READ_FAILED';
  static readonly WRITE_FAILED: string = 'WRITE_FAILED';
}

export class AppError {
  code: string;
  message: string;
  itemId?: string;

  constructor(code: string, message: string, itemId?: string) {
    this.code = code;
    this.message = message;
    this.itemId = itemId;
  }
}

export class OperationResult<T> {
  ok: boolean;
  value?: T;
  error?: AppError;

  constructor(ok: boolean, value?: T, error?: AppError) {
    this.ok = ok;
    this.value = value;
    this.error = error;
  }

  static success<T>(value: T): OperationResult<T> {
    return new OperationResult<T>(true, value, undefined);
  }

  static failure<T>(code: string, message: string): OperationResult<T> {
    return new OperationResult<T>(false, undefined, new AppError(code, message));
  }
}

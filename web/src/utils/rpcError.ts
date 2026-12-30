export type RpcErrorCode =
  | 'VALIDATION_FAILED'
  | 'UNAUTHORIZED'
  | 'PERMISSION_DENIED'
  | 'NOT_FOUND'
  | 'METHOD_NOT_ALLOWED'
  | 'IDEMPOTENCY_CONFLICT'
  | 'CONFLICT'
  | 'FOREIGN_KEY_VIOLATION'
  | 'PAYLOAD_TOO_LARGE'
  | 'UNSUPPORTED_MEDIA_TYPE'
  | 'UPSTREAM_ERROR'
  | 'SERVICE_UNAVAILABLE'
  | 'INTERNAL_ERROR';

export interface ProblemDetails {
  /** RFC 9457 problem type URI, e.g. urn:tradeflow:problem:validation-failed */
  type: string;
  /** RFC 9457 short summary of the problem type */
  title: string;
  /** RFC 9457 HTTP status code */
  status: number;
  /** RFC 9457 human-readable explanation specific to this occurrence */
  detail: string;
  /** RFC 9457 optional URI reference for this specific occurrence */
  instance?: string;
  /** Uniform RPC canonical error code */
  code: RpcErrorCode;
  /** Uniform RPC human-readable message (mirrors detail) */
  message: string;
  /** Uniform RPC structured metadata */
  details?: Record<string, unknown>;
  /** Original Postgres SQLSTATE / PostgREST code when available */
  pgCode?: string;
}

type ProblemMeta = {
  status: number;
  slug: string;
  title: string;
  defaultMessage: string;
};

export const DEFAULT_RPC_ERROR_MESSAGE = 'Something went wrong. Please try again.';

const PROBLEM_META: Record<RpcErrorCode, ProblemMeta> = {
  VALIDATION_FAILED: {
    status: 400,
    slug: 'validation-failed',
    title: 'Validation failed',
    defaultMessage: 'Please check the entered values and try again.',
  },
  UNAUTHORIZED: {
    status: 401,
    slug: 'unauthorized',
    title: 'Authentication required',
    defaultMessage: 'Your session has expired. Please sign in again.',
  },
  PERMISSION_DENIED: {
    status: 403,
    slug: 'permission-denied',
    title: 'Permission denied',
    defaultMessage: 'You do not have permission to perform this action.',
  },
  NOT_FOUND: {
    status: 404,
    slug: 'not-found',
    title: 'Resource not found',
    defaultMessage: 'The requested record could not be found.',
  },
  METHOD_NOT_ALLOWED: {
    status: 405,
    slug: 'method-not-allowed',
    title: 'Method not allowed',
    defaultMessage: 'This operation is not supported.',
  },
  IDEMPOTENCY_CONFLICT: {
    status: 409,
    slug: 'idempotency-conflict',
    title: 'Idempotency conflict',
    defaultMessage: 'This request was already processed.',
  },
  CONFLICT: {
    status: 409,
    slug: 'conflict',
    title: 'Resource conflict',
    defaultMessage: 'This record already exists or was modified concurrently.',
  },
  FOREIGN_KEY_VIOLATION: {
    status: 409,
    slug: 'foreign-key-violation',
    title: 'Reference conflict',
    defaultMessage: 'Cannot complete this action because the record is referenced elsewhere.',
  },
  PAYLOAD_TOO_LARGE: {
    status: 413,
    slug: 'payload-too-large',
    title: 'Payload too large',
    defaultMessage: 'The uploaded file or request exceeds the size limit.',
  },
  UNSUPPORTED_MEDIA_TYPE: {
    status: 415,
    slug: 'unsupported-media-type',
    title: 'Unsupported media type',
    defaultMessage: 'This file or content type is not supported.',
  },
  UPSTREAM_ERROR: {
    status: 502,
    slug: 'upstream-error',
    title: 'Upstream service error',
    defaultMessage: 'An external service failed to respond. Please try again.',
  },
  SERVICE_UNAVAILABLE: {
    status: 503,
    slug: 'service-unavailable',
    title: 'Service unavailable',
    defaultMessage: 'Service is temporarily unavailable. Please try again shortly.',
  },
  INTERNAL_ERROR: {
    status: 500,
    slug: 'internal-error',
    title: 'Internal server error',
    defaultMessage: DEFAULT_RPC_ERROR_MESSAGE,
  },
};

const KNOWN_CODES = new Set<string>(Object.keys(PROBLEM_META));

const RAW_SQL_NOISE_RE =
  /\b(relation\s+"|syntax\s+error|column\s+"|operator\s+does\s+not\s+exist|null\s+value\s+in\s+column|violates\s+foreign\s+key|violates\s+unique\s+constraint|violates\s+check\s+constraint|invalid\s+input\s+syntax|duplicate\s+key\s+value)\b/i;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function asKnownCode(value: unknown): RpcErrorCode | null {
  if (typeof value !== 'string') return null;
  const upper = value.trim().toUpperCase();
  return KNOWN_CODES.has(upper) ? (upper as RpcErrorCode) : null;
}

function asNonEmptyString(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const trimmed = value.trim();
  return trimmed ? trimmed : undefined;
}

function isSafeUserMessage(message: string | undefined): message is string {
  if (!message) return false;
  return !RAW_SQL_NOISE_RE.test(message);
}

function parseEmbeddedProblemJson(rawDetails: unknown): Record<string, unknown> | null {
  if (isRecord(rawDetails)) {
    return rawDetails;
  }
  if (typeof rawDetails === 'string') {
    const trimmed = rawDetails.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        const parsed: unknown = JSON.parse(trimmed);
        if (isRecord(parsed)) return parsed;
      } catch {
        return null;
      }
    }
  }
  return null;
}

function mapPgOrHttpToCode(
  pgCode: string | undefined,
  httpStatus: number | undefined,
  rawMessage: string | undefined,
  rawDetailsText: string | undefined,
  hint: string | undefined,
): RpcErrorCode {
  const hintCode = asKnownCode(hint);
  if (hintCode) return hintCode;

  const combined = `${rawMessage ?? ''} ${rawDetailsText ?? ''}`.toLowerCase();

  if (pgCode === '42501') return 'PERMISSION_DENIED';
  if (pgCode === '23505') {
    if (combined.includes('idempoten')) return 'IDEMPOTENCY_CONFLICT';
    return 'CONFLICT';
  }
  if (pgCode === '23503') return 'FOREIGN_KEY_VIOLATION';
  if (pgCode === '22023' || pgCode === '22P02' || pgCode === '23502' || pgCode === '23514') {
    return 'VALIDATION_FAILED';
  }
  if (pgCode === 'P0002' || pgCode === 'PGRST116') return 'NOT_FOUND';
  if (pgCode === '28000' || pgCode === '28P01' || pgCode === 'PGRST301' || pgCode === 'PGRST302') {
    return 'UNAUTHORIZED';
  }
  if (pgCode === '40001' || pgCode === '55P03') return 'CONFLICT';
  if (pgCode === '53300' || pgCode === '57P03') return 'SERVICE_UNAVAILABLE';

  if (
    combined.includes('row-level security') ||
    combined.includes('permission denied') ||
    combined.includes('access denied') ||
    combined.includes('not allowed for tenant')
  ) {
    return 'PERMISSION_DENIED';
  }
  if (combined.includes('idempotency conflict') || combined.includes('idempotency_conflict')) {
    return 'IDEMPOTENCY_CONFLICT';
  }
  if (combined.includes('jwt expired') || combined.includes('invalid jwt')) {
    return 'UNAUTHORIZED';
  }

  switch (httpStatus) {
    case 400:
    case 422:
      return 'VALIDATION_FAILED';
    case 401:
      return 'UNAUTHORIZED';
    case 403:
      return 'PERMISSION_DENIED';
    case 404:
      return 'NOT_FOUND';
    case 405:
      return 'METHOD_NOT_ALLOWED';
    case 409:
      return 'CONFLICT';
    case 413:
      return 'PAYLOAD_TOO_LARGE';
    case 415:
      return 'UNSUPPORTED_MEDIA_TYPE';
    case 502:
    case 504:
      return 'UPSTREAM_ERROR';
    case 503:
      return 'SERVICE_UNAVAILABLE';
    default:
      return 'INTERNAL_ERROR';
  }
}

export function buildProblemDetails(
  code: RpcErrorCode,
  message?: string,
  extra: {
    status?: number;
    title?: string;
    type?: string;
    instance?: string;
    details?: Record<string, unknown>;
    pgCode?: string;
  } = {},
): ProblemDetails {
  const meta = PROBLEM_META[code] ?? PROBLEM_META.INTERNAL_ERROR;
  const resolvedMessage = asNonEmptyString(message) ?? meta.defaultMessage;

  const problem: ProblemDetails = {
    type: asNonEmptyString(extra.type) ?? `urn:tradeflow:problem:${meta.slug}`,
    title: asNonEmptyString(extra.title) ?? meta.title,
    status: typeof extra.status === 'number' && Number.isFinite(extra.status) ? extra.status : meta.status,
    detail: resolvedMessage,
    code,
    message: resolvedMessage,
  };

  if (extra.instance) {
    problem.instance = extra.instance;
  }
  if (extra.details && Object.keys(extra.details).length > 0) {
    problem.details = extra.details;
  }
  if (extra.pgCode) {
    problem.pgCode = extra.pgCode;
  }

  return problem;
}

/**
 * Normalizes any Supabase PostgREST error, Postgres `raise_rpc_problem` exception,
 * Edge Function RFC 9457 Problem Details payload, `{ success: false, error }` envelope,
 * or JS Error into a uniform RFC 9457 ProblemDetails object.
 */
export function normalizeRpcError(
  input: unknown,
  fallbackMessage = DEFAULT_RPC_ERROR_MESSAGE,
): ProblemDetails {
  if (!input) {
    return buildProblemDetails('INTERNAL_ERROR', fallbackMessage);
  }

  if (typeof input === 'string') {
    const trimmed = input.trim();
    return buildProblemDetails(
      'INTERNAL_ERROR',
      isSafeUserMessage(trimmed) ? trimmed : fallbackMessage,
    );
  }

  if (input instanceof Error && !('code' in input) && !('status' in input) && !('details' in input)) {
    const msg = asNonEmptyString(input.message);
    return buildProblemDetails(
      'INTERNAL_ERROR',
      isSafeUserMessage(msg) ? msg : fallbackMessage,
    );
  }

  if (!isRecord(input)) {
    return buildProblemDetails('INTERNAL_ERROR', fallbackMessage);
  }

  const rawCode = asNonEmptyString(input.code);
  const directKnownCode = asKnownCode(rawCode);
  const rawHint = asNonEmptyString(input.hint);
  const rawStatus = typeof input.status === 'number' ? input.status : undefined;
  const rawMessage =
    asNonEmptyString(input.detail) ??
    asNonEmptyString(input.message) ??
    asNonEmptyString(input.error);

  // 1. Check for embedded RFC 9457 JSON in PostgREST `details` (from `public.raise_rpc_problem`)
  const embedded = parseEmbeddedProblemJson(input.details);
  if (embedded && (asKnownCode(embedded.code) || typeof embedded.type === 'string')) {
    const embeddedCode =
      asKnownCode(embedded.code) ??
      asKnownCode(rawHint) ??
      mapPgOrHttpToCode(rawCode, rawStatus, rawMessage, undefined, rawHint);
    const embeddedMessage =
      asNonEmptyString(embedded.detail) ??
      asNonEmptyString(embedded.message) ??
      (isSafeUserMessage(rawMessage) ? rawMessage : undefined);
    const nestedDetails = isRecord(embedded.details) ? embedded.details : undefined;

    return buildProblemDetails(embeddedCode, embeddedMessage ?? fallbackMessage, {
      status: typeof embedded.status === 'number' ? embedded.status : rawStatus,
      title: asNonEmptyString(embedded.title),
      type: asNonEmptyString(embedded.type),
      instance: asNonEmptyString(embedded.instance),
      ...(nestedDetails ? { details: nestedDetails } : {}),
      ...(rawCode && !directKnownCode ? { pgCode: rawCode } : {}),
    });
  }

  // 2. Direct RFC 9457 Problem Details or uniform `{ code, message, details }` envelope
  if (directKnownCode || (typeof input.type === 'string' && input.type.startsWith('urn:tradeflow:problem:'))) {
    const code =
      directKnownCode ??
      mapPgOrHttpToCode(undefined, rawStatus, rawMessage, undefined, rawHint);
    const detailsObj = isRecord(input.details) ? input.details : undefined;
    const resolvedMessage =
      isSafeUserMessage(rawMessage)
        ? rawMessage
        : PROBLEM_META[code].defaultMessage || fallbackMessage;

    return buildProblemDetails(code, resolvedMessage, {
      ...(rawStatus !== undefined ? { status: rawStatus } : {}),
      ...(asNonEmptyString(input.title) ? { title: asNonEmptyString(input.title) } : {}),
      ...(asNonEmptyString(input.type) ? { type: asNonEmptyString(input.type) } : {}),
      ...(asNonEmptyString(input.instance) ? { instance: asNonEmptyString(input.instance) } : {}),
      ...(detailsObj ? { details: detailsObj } : {}),
    });
  }

  // 3. Raw Postgres / PostgREST / legacy `{ success: false, error }` error
  const rawDetailsText = typeof input.details === 'string' ? input.details : undefined;
  const mappedCode = mapPgOrHttpToCode(rawCode, rawStatus, rawMessage, rawDetailsText, rawHint);
  const meta = PROBLEM_META[mappedCode];

  let userMessage: string;
  if (mappedCode === 'PERMISSION_DENIED' && !isSafeUserMessage(rawMessage)) {
    userMessage = meta.defaultMessage;
  } else if (
    (rawCode === '23505' || rawCode === '23503' || rawCode === '42501') &&
    (!rawMessage || !isSafeUserMessage(rawMessage) || /^duplicate key|^new row violates|^permission denied for/i.test(rawMessage))
  ) {
    userMessage = meta.defaultMessage;
  } else if (isSafeUserMessage(rawMessage)) {
    userMessage = rawMessage;
  } else {
    userMessage = mappedCode === 'INTERNAL_ERROR' ? fallbackMessage : meta.defaultMessage;
  }

  const structuredDetails: Record<string, unknown> = {};
  if (isRecord(input.details)) {
    Object.assign(structuredDetails, input.details);
  } else if (rawDetailsText) {
    structuredDetails.raw = rawDetailsText;
  }
  if (rawHint) {
    structuredDetails.hint = rawHint;
  }

  return buildProblemDetails(mappedCode, userMessage, {
    ...(rawStatus !== undefined ? { status: rawStatus } : {}),
    ...(Object.keys(structuredDetails).length > 0 ? { details: structuredDetails } : {}),
    ...(rawCode ? { pgCode: rawCode } : {}),
  });
}

export function isPermissionError(error: unknown): boolean {
  return normalizeRpcError(error).code === 'PERMISSION_DENIED';
}

export function isValidationError(error: unknown): boolean {
  return normalizeRpcError(error).code === 'VALIDATION_FAILED';
}

export function isIdempotencyConflict(error: unknown): boolean {
  return normalizeRpcError(error).code === 'IDEMPOTENCY_CONFLICT';
}

export function isRetryableRpcError(error: unknown): boolean {
  const problem = normalizeRpcError(error);
  return (
    problem.code === 'SERVICE_UNAVAILABLE' ||
    problem.code === 'UPSTREAM_ERROR' ||
    problem.code === 'INTERNAL_ERROR' ||
    problem.pgCode === '40001' ||
    problem.pgCode === '55P03'
  );
}

export function formatProblemDetailsSummary(problem: ProblemDetails): string {
  const parts = [`[${problem.code}] ${problem.message}`];
  if (problem.pgCode) {
    parts.push(`SQLSTATE: ${problem.pgCode}`);
  }
  if (problem.details && Object.keys(problem.details).length > 0) {
    parts.push(`Details: ${JSON.stringify(problem.details)}`);
  }
  return parts.join('\n');
}

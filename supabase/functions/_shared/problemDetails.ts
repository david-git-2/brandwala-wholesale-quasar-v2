export type ProblemCode =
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
  | 'INTERNAL_ERROR'

export type ProblemDetails = {
  type: string
  title: string
  status: number
  detail: string
  instance?: string
  code: ProblemCode
  message: string
  details?: Record<string, unknown>
  success?: false
  error: string
}

type ProblemMeta = {
  status: number
  slug: string
  title: string
}

const PROBLEM_META: Record<ProblemCode, ProblemMeta> = {
  VALIDATION_FAILED: {
    status: 400,
    slug: 'validation-failed',
    title: 'Validation failed',
  },
  UNAUTHORIZED: {
    status: 401,
    slug: 'unauthorized',
    title: 'Authentication required',
  },
  PERMISSION_DENIED: {
    status: 403,
    slug: 'permission-denied',
    title: 'Permission denied',
  },
  NOT_FOUND: {
    status: 404,
    slug: 'not-found',
    title: 'Resource not found',
  },
  METHOD_NOT_ALLOWED: {
    status: 405,
    slug: 'method-not-allowed',
    title: 'Method not allowed',
  },
  IDEMPOTENCY_CONFLICT: {
    status: 409,
    slug: 'idempotency-conflict',
    title: 'Idempotency conflict',
  },
  CONFLICT: {
    status: 409,
    slug: 'conflict',
    title: 'Resource conflict',
  },
  FOREIGN_KEY_VIOLATION: {
    status: 409,
    slug: 'foreign-key-violation',
    title: 'Reference conflict',
  },
  PAYLOAD_TOO_LARGE: {
    status: 413,
    slug: 'payload-too-large',
    title: 'Payload too large',
  },
  UNSUPPORTED_MEDIA_TYPE: {
    status: 415,
    slug: 'unsupported-media-type',
    title: 'Unsupported media type',
  },
  UPSTREAM_ERROR: {
    status: 502,
    slug: 'upstream-error',
    title: 'Upstream service error',
  },
  SERVICE_UNAVAILABLE: {
    status: 503,
    slug: 'service-unavailable',
    title: 'Service unavailable',
  },
  INTERNAL_ERROR: {
    status: 500,
    slug: 'internal-error',
    title: 'Internal server error',
  },
}

export function statusToProblemCode(status: number): ProblemCode {
  switch (status) {
    case 400:
    case 422:
      return 'VALIDATION_FAILED'
    case 401:
      return 'UNAUTHORIZED'
    case 403:
      return 'PERMISSION_DENIED'
    case 404:
      return 'NOT_FOUND'
    case 405:
      return 'METHOD_NOT_ALLOWED'
    case 409:
      return 'CONFLICT'
    case 413:
      return 'PAYLOAD_TOO_LARGE'
    case 415:
      return 'UNSUPPORTED_MEDIA_TYPE'
    case 502:
    case 504:
      return 'UPSTREAM_ERROR'
    case 503:
      return 'SERVICE_UNAVAILABLE'
    default:
      return 'INTERNAL_ERROR'
  }
}

export type ProblemResponseOptions = {
  status?: number
  details?: Record<string, unknown>
  instance?: string
  headers?: Record<string, string>
  includeSuccessFalse?: boolean
  extra?: Record<string, unknown>
}

export function createProblemDetails(
  code: ProblemCode,
  message: string,
  opts: Omit<ProblemResponseOptions, 'headers'> = {},
): ProblemDetails & Record<string, unknown> {
  const meta = PROBLEM_META[code] ?? PROBLEM_META.INTERNAL_ERROR
  const trimmed = message.trim() || meta.title
  const status = opts.status ?? meta.status

  const body: ProblemDetails & Record<string, unknown> = {
    ...(opts.includeSuccessFalse ? { success: false as const } : {}),
    type: `urn:tradeflow:problem:${meta.slug}`,
    title: meta.title,
    status,
    detail: trimmed,
    ...(opts.instance ? { instance: opts.instance } : {}),
    code,
    message: trimmed,
    ...(opts.details && Object.keys(opts.details).length > 0 ? { details: opts.details } : {}),
    error: trimmed,
    ...(opts.extra ?? {}),
  }

  return body
}

export function problemResponse(
  code: ProblemCode,
  message: string,
  opts: ProblemResponseOptions = {},
): Response {
  const body = createProblemDetails(code, message, opts)
  return new Response(JSON.stringify(body), {
    status: body.status,
    headers: {
      ...(opts.headers ?? {}),
      'content-type': 'application/problem+json; charset=utf-8',
    },
  })
}

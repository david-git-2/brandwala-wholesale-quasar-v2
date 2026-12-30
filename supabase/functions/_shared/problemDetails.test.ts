import { assertEquals } from 'jsr:@std/assert@1'
import { createProblemDetails, problemResponse, statusToProblemCode } from './problemDetails.ts'

Deno.test('problemDetails: builds RFC 9457 + uniform contract for IDEMPOTENCY_CONFLICT', () => {
  const problem = createProblemDetails('IDEMPOTENCY_CONFLICT', 'Payment already posted', {
    details: { idempotency_key: 'pay-001' },
    instance: '/functions/v1/payments',
    includeSuccessFalse: true,
  })

  assertEquals(problem, {
    success: false,
    type: 'urn:tradeflow:problem:idempotency-conflict',
    title: 'Idempotency conflict',
    status: 409,
    detail: 'Payment already posted',
    instance: '/functions/v1/payments',
    code: 'IDEMPOTENCY_CONFLICT',
    message: 'Payment already posted',
    details: { idempotency_key: 'pay-001' },
    error: 'Payment already posted',
  })
})

Deno.test('problemDetails: problemResponse sets application/problem+json content-type and status', async () => {
  const res = problemResponse('PERMISSION_DENIED', 'Tenant mismatch', {
    details: { tenant_id: 12 },
    headers: { 'access-control-allow-origin': '*' },
  })

  assertEquals(res.status, 403)
  assertEquals(res.headers.get('content-type'), 'application/problem+json; charset=utf-8')
  assertEquals(res.headers.get('access-control-allow-origin'), '*')

  const body = await res.json()
  assertEquals(body.type, 'urn:tradeflow:problem:permission-denied')
  assertEquals(body.code, 'PERMISSION_DENIED')
  assertEquals(body.message, 'Tenant mismatch')
  assertEquals(body.details, { tenant_id: 12 })
})

Deno.test('problemDetails: statusToProblemCode maps common HTTP statuses', () => {
  assertEquals(statusToProblemCode(400), 'VALIDATION_FAILED')
  assertEquals(statusToProblemCode(401), 'UNAUTHORIZED')
  assertEquals(statusToProblemCode(403), 'PERMISSION_DENIED')
  assertEquals(statusToProblemCode(404), 'NOT_FOUND')
  assertEquals(statusToProblemCode(409), 'CONFLICT')
  assertEquals(statusToProblemCode(502), 'UPSTREAM_ERROR')
  assertEquals(statusToProblemCode(503), 'SERVICE_UNAVAILABLE')
  assertEquals(statusToProblemCode(599), 'INTERNAL_ERROR')
})

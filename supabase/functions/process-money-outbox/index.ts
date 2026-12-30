import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { problemResponse, type ProblemCode } from '../_shared/problemDetails.ts'

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST, OPTIONS',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type, x-outbox-secret',
}

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'content-type': 'application/json' },
  })
}

function errorResponse(code: ProblemCode, message: string, details?: Record<string, unknown>) {
  return problemResponse(code, message, {
    details,
    headers: CORS_HEADERS,
    includeSuccessFalse: true,
    instance: '/functions/v1/process-money-outbox',
  })
}

function timingSafeEqualString(a: string, b: string): boolean {
  const enc = new TextEncoder()
  const aBytes = enc.encode(a)
  const bBytes = enc.encode(b)
  if (aBytes.length !== bBytes.length) return false
  let diff = 0
  for (let i = 0; i < aBytes.length; i++) {
    diff |= aBytes[i] ^ bBytes[i]
  }
  return diff === 0
}

function isAuthorizedWorker(req: Request, serviceRoleKey: string, workerSecret: string): boolean {
  const authHeader = req.headers.get('Authorization') ?? ''
  const headerSecret = req.headers.get('X-Outbox-Secret') ?? ''

  if (workerSecret) {
    if (timingSafeEqualString(headerSecret, workerSecret)) return true
    if (timingSafeEqualString(authHeader, `Bearer ${workerSecret}`)) return true
  }

  // Allow internal Supabase cron/service_role invocations
  if (serviceRoleKey && timingSafeEqualString(authHeader, `Bearer ${serviceRoleKey}`)) {
    return true
  }

  return false
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS })
  }

  if (req.method !== 'POST') {
    return errorResponse('METHOD_NOT_ALLOWED', 'Method not allowed')
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? ''
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
  const workerSecret = Deno.env.get('OUTBOX_WORKER_SECRET') ?? ''
  if (!supabaseUrl || !serviceRoleKey) {
    return errorResponse('INTERNAL_ERROR', 'Missing Supabase env')
  }

  if (!isAuthorizedWorker(req, serviceRoleKey, workerSecret)) {
    return errorResponse('UNAUTHORIZED', 'Unauthorized')
  }

  let limit = 100
  try {
    const body = await req.json()
    if (typeof body?.limit === 'number' && Number.isFinite(body.limit)) {
      limit = Math.min(500, Math.max(1, Math.floor(body.limit)))
    }
  } catch {
    // empty body is fine
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey)

  const { data, error } = await supabase.rpc('process_money_kernel_outbox_batch', {
    p_limit: limit,
  })

  if (error) {
    return errorResponse('INTERNAL_ERROR', error.message, {
      rpc: 'process_money_kernel_outbox_batch',
      pg_code: error.code,
    })
  }

  return jsonResponse((data as Record<string, unknown>) ?? { success: false })
})

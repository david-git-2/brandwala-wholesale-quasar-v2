import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { problemResponse, type ProblemCode } from '../_shared/problemDetails.ts'

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST, OPTIONS',
  'access-control-allow-headers': '*',
}

const THRIFT_FOLDER_PREFIXES = [
  'thrift-inventory-images/',
  'thrift_stocks/',
  'thrift-stocks/',
]

const THRIFT_ROOT_FOLDER_SEGMENTS = [
  'thrift-inventory-images',
  'thrift_stocks',
  'thrift-stocks',
]

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'content-type': 'application/json' },
  })
}

function errorResponse(
  code: ProblemCode,
  message: string,
  opts: {
    status?: number
    details?: Record<string, unknown>
    extra?: Record<string, unknown>
  } = {},
) {
  return problemResponse(code, message, {
    ...opts,
    headers: CORS_HEADERS,
    instance: '/functions/v1/cloudinary-delete',
  })
}

export function parseCloudinaryPublicId(
  imageUrl: string,
  expectedCloudName?: string,
): string | null {
  let parsed: URL
  try {
    parsed = new URL(imageUrl)
  } catch {
    return null
  }

  if (parsed.hostname !== 'res.cloudinary.com') return null

  const match = parsed.pathname.match(/^\/([^/]+)\/image\/upload\/(.+)$/)
  if (!match) return null

  const cloudName = match[1]
  if (expectedCloudName && cloudName !== expectedCloudName) return null

  const segments = match[2].split('/')
  const versionIdx = segments.findIndex((segment) => /^v\d+$/.test(segment))

  let publicIdSegments: string[]
  if (versionIdx !== -1) {
    publicIdSegments = segments.slice(versionIdx + 1)
  } else {
    const folderIdx = segments.findIndex(
      (segment) =>
        THRIFT_ROOT_FOLDER_SEGMENTS.includes(segment) || /^shipment-\d+$/.test(segment),
    )
    publicIdSegments = folderIdx !== -1 ? segments.slice(folderIdx) : segments
  }

  if (publicIdSegments.length === 0) return null

  const lastIdx = publicIdSegments.length - 1
  publicIdSegments[lastIdx] = publicIdSegments[lastIdx].replace(/\.[^.]+$/, '')

  return publicIdSegments.join('/')
}

function isThriftPublicId(publicId: string): boolean {
  if (THRIFT_FOLDER_PREFIXES.some((prefix) => publicId.startsWith(prefix))) {
    return true
  }
  return /^shipment-\d+\//.test(publicId)
}

type CloudinaryDestroyResult =
  | { ok: true; result: string }
  | { ok: false; status: number; message: string }

async function destroyCloudinaryImage(
  cloudName: string,
  apiKey: string,
  apiSecret: string,
  publicId: string,
): Promise<CloudinaryDestroyResult> {
  const credentials = btoa(`${apiKey}:${apiSecret}`)
  const body = new URLSearchParams({ public_id: publicId })

  const response = await fetch(`https://api.cloudinary.com/v1_1/${cloudName}/image/destroy`, {
    method: 'POST',
    headers: {
      Authorization: `Basic ${credentials}`,
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body,
  })

  const text = await response.text()
  let parsed: { result?: string; error?: { message?: string } } = {}
  try {
    parsed = JSON.parse(text)
  } catch {
    // keep empty parsed object
  }

  if (response.ok) {
    const result = parsed.result ?? 'ok'
    if (result === 'ok' || result === 'not found') {
      return { ok: true, result }
    }
    return {
      ok: false,
      status: response.status,
      message: parsed.error?.message || `Unexpected Cloudinary result: ${result}`,
    }
  }

  return {
    ok: false,
    status: response.status,
    message: parsed.error?.message || text || `HTTP ${response.status}`,
  }
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { status: 200, headers: CORS_HEADERS })
  }

  if (request.method !== 'POST') {
    return errorResponse('METHOD_NOT_ALLOWED', 'Method not allowed')
  }

  const cloudName = Deno.env.get('CLOUDINARY_CLOUD_NAME')?.trim()
  const apiKey = Deno.env.get('CLOUDINARY_API_KEY')?.trim()
  const apiSecret = Deno.env.get('CLOUDINARY_API_SECRET')?.trim()
  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const supabaseAnonKey = Deno.env.get('SUPABASE_ANON_KEY')

  if (!cloudName || !apiKey || !apiSecret || !supabaseUrl || !supabaseAnonKey) {
    return errorResponse('INTERNAL_ERROR', 'Server configuration missing')
  }

  const authHeader = request.headers.get('Authorization')
  if (!authHeader) {
    return errorResponse('UNAUTHORIZED', 'Unauthorized')
  }

  const supabase = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authHeader } },
  })

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser()

  if (authError || !user) {
    return errorResponse('UNAUTHORIZED', 'Unauthorized')
  }

  let payload: { imageUrl?: string }
  try {
    payload = await request.json()
  } catch {
    return errorResponse('VALIDATION_FAILED', 'Invalid JSON body')
  }

  const imageUrl = payload.imageUrl?.trim()
  if (!imageUrl) {
    return errorResponse('VALIDATION_FAILED', 'imageUrl is required', {
      details: { field: 'imageUrl' },
    })
  }

  const publicId = parseCloudinaryPublicId(imageUrl, cloudName)
  if (!publicId || !isThriftPublicId(publicId)) {
    return errorResponse('VALIDATION_FAILED', 'Invalid or disallowed Cloudinary image URL', {
      details: { field: 'imageUrl' },
    })
  }

  // ASVS V4.2 — Verify tenant/shipment authorization via caller's RLS-scoped JWT
  const shipmentMatch = publicId.match(/^shipment-(\d+)\//)
  if (shipmentMatch) {
    const shipmentId = Number.parseInt(shipmentMatch[1], 10)
    const { data: shipmentRow, error: shipmentErr } = await supabase
      .from('global_shipments')
      .select('id')
      .eq('id', shipmentId)
      .maybeSingle()

    if (shipmentErr || !shipmentRow) {
      return errorResponse('PERMISSION_DENIED', 'Forbidden: shipment not accessible to caller', {
        details: { shipment_id: shipmentId },
      })
    }
  } else {
    const userEmail = (user.email ?? '').trim().toLowerCase()
    if (!userEmail) {
      return errorResponse('PERMISSION_DENIED', 'Forbidden: active tenant membership required')
    }
    const { data: membershipRow, error: membershipErr } = await supabase
      .from('memberships')
      .select('id')
      .eq('is_active', true)
      .limit(1)
      .maybeSingle()

    if (membershipErr || !membershipRow) {
      return errorResponse('PERMISSION_DENIED', 'Forbidden: active tenant membership required')
    }
  }

  try {
    const result = await destroyCloudinaryImage(cloudName, apiKey, apiSecret, publicId)

    if (result.ok) {
      return jsonResponse({ success: true, result: result.result })
    }

    console.error('Cloudinary destroy failed:', result.status, result.message, 'publicId:', publicId)
    return errorResponse('UPSTREAM_ERROR', 'Failed to delete image from Cloudinary', {
      details: {
        upstream_status: result.status,
        upstream_message: result.message,
        public_id: publicId,
      },
      extra: { publicId },
    })
  } catch (err) {
    console.error('Cloudinary delete error:', err)
    return errorResponse('INTERNAL_ERROR', 'Unexpected delete error')
  }
})

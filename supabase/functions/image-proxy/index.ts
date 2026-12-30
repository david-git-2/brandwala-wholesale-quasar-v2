import { problemResponse, statusToProblemCode, type ProblemCode } from '../_shared/problemDetails.ts'

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, OPTIONS',
  'access-control-allow-headers': '*',
}

function errorResponse(code: ProblemCode, message: string, details?: Record<string, unknown>) {
  return problemResponse(code, message, {
    details,
    headers: CORS_HEADERS,
    instance: '/functions/v1/image-proxy',
  })
}

const MAX_REDIRECTS = 3
const MAX_CONTENT_BYTES = 15 * 1024 * 1024 // 15 MB

function isPrivateIpv4Octets(a: number, b: number): boolean {
  if (a === 0 || a === 10 || a === 127) return true
  if (a === 100 && b >= 64 && b <= 127) return true // CGNAT 100.64.0.0/10
  if (a === 169 && b === 254) return true // Link-local / cloud metadata
  if (a === 172 && b >= 16 && b <= 31) return true // RFC 1918
  if (a === 192 && b === 168) return true // RFC 1918
  if (a >= 224) return true // Multicast / reserved
  return false
}

function parseDottedIpv4(host: string): [number, number, number, number] | null {
  const parts = host.split('.')
  if (parts.length !== 4) return null
  const nums: number[] = []
  for (const part of parts) {
    if (!part) return null
    let n: number
    if (/^0x[0-9a-f]+$/i.test(part)) {
      n = Number.parseInt(part, 16)
    } else if (/^0[0-7]+$/.test(part)) {
      n = Number.parseInt(part, 8)
    } else if (/^\d+$/.test(part)) {
      n = Number.parseInt(part, 10)
    } else {
      return null
    }
    if (!Number.isFinite(n) || n < 0 || n > 255) return null
    nums.push(n)
  }
  return [nums[0], nums[1], nums[2], nums[3]]
}

export const isPrivateHost = (hostname: string) => {
  const value = hostname.trim().toLowerCase().replace(/^\[|\]$/g, '').replace(/\.$/, '')
  if (!value) return true

  if (
    value === 'localhost' ||
    value.endsWith('.localhost') ||
    value.endsWith('.local') ||
    value.endsWith('.internal') ||
    value === 'metadata.google.internal' ||
    value === '::' ||
    value === '::1' ||
    value === '0:0:0:0:0:0:0:0' ||
    value === '0:0:0:0:0:0:0:1' ||
    value.startsWith('::ffff:') ||
    value.startsWith('fe80:') ||
    value.startsWith('fc') ||
    value.startsWith('fd')
  ) {
    return true
  }

  // Block integer / hex single-token IPv4 encodings (e.g. 2130706433, 0x7f000001)
  if (/^\d+$/.test(value) || /^0x[0-9a-f]+$/i.test(value)) {
    return true
  }

  const ipv4 = parseDottedIpv4(value)
  if (ipv4) {
    return isPrivateIpv4Octets(ipv4[0], ipv4[1])
  }

  return false
}

function isAllowedHost(hostname: string, allowlistRaw: string): boolean {
  const trimmed = allowlistRaw.trim()
  if (!trimmed) return true
  const host = hostname.trim().toLowerCase().replace(/\.$/, '')
  const allowed = trimmed
    .split(',')
    .map((h) => h.trim().toLowerCase())
    .filter(Boolean)
  return allowed.some((entry) => host === entry || host.endsWith(`.${entry}`))
}

async function verifyHmacSignature(
  targetUrl: string,
  expParam: string | null,
  sigParam: string | null,
  secret: string,
): Promise<boolean> {
  if (!expParam || !sigParam) return false
  const exp = Number.parseInt(expParam, 10)
  if (!Number.isFinite(exp) || exp < Math.floor(Date.now() / 1000)) return false

  const enc = new TextEncoder()
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  const mac = await crypto.subtle.sign('HMAC', key, enc.encode(`${targetUrl}|${exp}`))
  const expectedHex = Array.from(new Uint8Array(mac))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')

  if (expectedHex.length !== sigParam.length) return false
  let diff = 0
  for (let i = 0; i < expectedHex.length; i++) {
    diff |= expectedHex.charCodeAt(i) ^ sigParam.charCodeAt(i)
  }
  return diff === 0
}

function validateTargetUrl(rawUrl: string, allowlistRaw: string): { ok: true; url: URL } | { ok: false; status: number; message: string } {
  let targetUrl: URL
  try {
    targetUrl = new URL(rawUrl)
  } catch {
    return { ok: false, status: 400, message: 'Invalid url query parameter' }
  }

  if (!['http:', 'https:'].includes(targetUrl.protocol)) {
    return { ok: false, status: 400, message: 'Unsupported protocol' }
  }

  if (isPrivateHost(targetUrl.hostname)) {
    return { ok: false, status: 400, message: 'Private hosts are not allowed' }
  }

  if (!isAllowedHost(targetUrl.hostname, allowlistRaw)) {
    return { ok: false, status: 403, message: 'Host is not in allowlist' }
  }

  return { ok: true, url: targetUrl }
}

async function fetchWithValidatedRedirects(
  initialUrl: URL,
  allowlistRaw: string,
): Promise<Response | { errorStatus: number; errorMessage: string }> {
  let currentUrl = initialUrl
  for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
    const res = await fetch(currentUrl.toString(), {
      method: 'GET',
      redirect: 'manual',
      signal: AbortSignal.timeout(10_000),
      headers: {
        accept: 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
        'accept-language': 'en-GB,en;q=0.9',
        'user-agent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      },
    })

    if (res.status >= 300 && res.status < 400) {
      const location = res.headers.get('location')
      await res.body?.cancel()
      if (!location || hop === MAX_REDIRECTS) {
        return { errorStatus: 502, errorMessage: 'Too many or invalid redirects' }
      }
      const nextUrl = new URL(location, currentUrl).toString()
      const check = validateTargetUrl(nextUrl, allowlistRaw)
      if (!check.ok) {
        return { errorStatus: check.status, errorMessage: check.message }
      }
      currentUrl = check.url
      continue
    }

    return res
  }

  return { errorStatus: 502, errorMessage: 'Too many redirects' }
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', {
      status: 200,
      headers: CORS_HEADERS,
    })
  }

  if (request.method !== 'GET') {
    return errorResponse('METHOD_NOT_ALLOWED', 'Method not allowed')
  }

  try {
    const requestUrl = new URL(request.url)
    const rawTarget = requestUrl.searchParams.get('url')

    if (!rawTarget) {
      return errorResponse('VALIDATION_FAILED', 'Missing url query parameter', {
        field: 'url',
      })
    }

    const hmacSecret = Deno.env.get('IMAGE_PROXY_HMAC_SECRET')?.trim() ?? ''
    if (hmacSecret) {
      const valid = await verifyHmacSignature(
        rawTarget,
        requestUrl.searchParams.get('exp'),
        requestUrl.searchParams.get('sig'),
        hmacSecret,
      )
      if (!valid) {
        return errorResponse('UNAUTHORIZED', 'Invalid or expired image proxy signature')
      }
    }

    const allowlistRaw = Deno.env.get('IMAGE_PROXY_ALLOWED_HOSTS') ?? ''
    const check = validateTargetUrl(rawTarget, allowlistRaw)
    if (!check.ok) {
      return errorResponse(statusToProblemCode(check.status), check.message, { field: 'url' })
    }

    const targetUrl = check.url
    let upstream: Response
    try {
      const result = await fetchWithValidatedRedirects(targetUrl, allowlistRaw)
      if (!(result instanceof Response)) {
        return errorResponse(statusToProblemCode(result.errorStatus), result.errorMessage)
      }
      upstream = result
    } catch (err) {
      if (
        targetUrl.protocol === 'https:' &&
        !(err instanceof DOMException && err.name === 'AbortError')
      ) {
        const httpUrl = new URL(targetUrl.toString())
        httpUrl.protocol = 'http:'
        const result = await fetchWithValidatedRedirects(httpUrl, allowlistRaw)
        if (!(result instanceof Response)) {
          return errorResponse(statusToProblemCode(result.errorStatus), result.errorMessage)
        }
        upstream = result
      } else {
        throw err
      }
    }

    if (!upstream.ok || !upstream.body) {
      return errorResponse('UPSTREAM_ERROR', `Upstream request failed: ${upstream.status}`, {
        upstream_status: upstream.status,
      })
    }

    const contentLengthHeader = upstream.headers.get('content-length')
    if (contentLengthHeader) {
      const contentLength = Number.parseInt(contentLengthHeader, 10)
      if (Number.isFinite(contentLength) && contentLength > MAX_CONTENT_BYTES) {
        await upstream.body.cancel()
        return errorResponse('PAYLOAD_TOO_LARGE', 'Upstream image exceeds size limit', {
          max_bytes: MAX_CONTENT_BYTES,
          content_length: contentLength,
        })
      }
    }

    const contentType = (upstream.headers.get('content-type') ?? '').trim()
    const normalizedType = contentType.toLowerCase().split(';')[0].trim()
    if (!normalizedType.startsWith('image/') || normalizedType === 'image/svg+xml') {
      await upstream.body.cancel()
      return errorResponse('UNSUPPORTED_MEDIA_TYPE', 'Unsupported upstream content type', {
        content_type: normalizedType || 'unknown',
      })
    }

    return new Response(upstream.body, {
      status: 200,
      headers: {
        ...CORS_HEADERS,
        'content-type': contentType,
        'cache-control': 'public, max-age=86400',
        'x-content-type-options': 'nosniff',
        'content-security-policy': "sandbox; default-src 'none'",
      },
    })
  } catch {
    return errorResponse('INTERNAL_ERROR', 'Unexpected proxy error')
  }
})

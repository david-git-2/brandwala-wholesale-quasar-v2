import { assertEquals, assertExists } from 'jsr:@std/assert@1'

let capturedHandler: ((req: Request) => Promise<Response>) | null = null
let fetchHandler: (input: string | URL | Request, init?: RequestInit) => Promise<Response> =
  () => Promise.reject(new Error('Unexpected unmocked fetch'))

;(Deno as unknown as { serve: (fn: (req: Request) => Promise<Response>) => unknown }).serve = (
  fn,
) => {
  capturedHandler = fn
  return { finished: Promise.resolve(), shutdown: async () => {} }
}

globalThis.fetch = (input: string | URL | Request, init?: RequestInit) =>
  fetchHandler(input, init)

await import('./index.ts')
const handler = capturedHandler!

function makeProxyRequest(targetUrl?: string, method = 'GET') {
  const url = targetUrl === undefined
    ? 'https://proj.supabase.co/functions/v1/image-proxy'
    : `https://proj.supabase.co/functions/v1/image-proxy?url=${encodeURIComponent(targetUrl)}`
  return new Request(url, { method })
}

Deno.test('image-proxy: OPTIONS returns 200 CORS preflight', async () => {
  const res = await handler(makeProxyRequest(undefined, 'OPTIONS'))
  assertEquals(res.status, 200)
  assertEquals(res.headers.get('access-control-allow-origin'), '*')
})

Deno.test('image-proxy: non-GET returns 405', async () => {
  const res = await handler(makeProxyRequest('https://cdn.example.com/a.jpg', 'POST'))
  assertEquals(res.status, 405)
})

Deno.test('image-proxy: missing or invalid url param returns 400', async () => {
  const resMissing = await handler(makeProxyRequest(undefined))
  assertEquals(resMissing.status, 400)

  const resInvalid = await handler(makeProxyRequest('not-a-valid-url'))
  assertEquals(resInvalid.status, 400)
})

Deno.test('image-proxy: unsupported protocols return 400', async () => {
  for (const bad of ['file:///etc/passwd', 'ftp://example.com/img.png', 'javascript:alert(1)']) {
    const res = await handler(makeProxyRequest(bad))
    assertEquals(res.status, 400, `Expected 400 for ${bad}`)
  }
})

Deno.test('image-proxy: blocks private IPv4/localhost/.local hosts with 400', async () => {
  const privateUrls = [
    'http://localhost/secret',
    'http://127.0.0.1:54321/rest/v1/',
    'http://10.0.0.1/admin',
    'http://192.168.1.10/router',
    'http://172.16.0.1/internal',
    'http://172.31.255.1/internal',
    'http://printer.local/status',
  ]
  for (const url of privateUrls) {
    const res = await handler(makeProxyRequest(url))
    assertEquals(res.status, 400, `Expected 400 for ${url}`)
  }
})

Deno.test('image-proxy: proxies valid image response with cache-control and content-type', async () => {
  const bytes = new Uint8Array([0xff, 0xd8, 0xff, 0xe0])
  fetchHandler = async () =>
    new Response(bytes, {
      status: 200,
      headers: { 'content-type': 'image/jpeg' },
    })

  const res = await handler(makeProxyRequest('https://res.cloudinary.com/demo/image/upload/v1/a.jpg'))
  assertEquals(res.status, 200)
  assertEquals(res.headers.get('content-type'), 'image/jpeg')
  assertEquals(res.headers.get('cache-control'), 'public, max-age=86400')
  const body = new Uint8Array(await res.arrayBuffer())
  assertEquals(body, bytes)
})

Deno.test('image-proxy: upstream 4xx/5xx returns 502', async () => {
  for (const status of [403, 404, 500, 503]) {
    fetchHandler = async () => new Response('err', { status })
    const res = await handler(makeProxyRequest('https://res.cloudinary.com/demo/image/upload/v1/a.jpg'))
    assertEquals(res.status, 502)
  }
})

// BUG-HUNT: isPrivateHost misses cloud metadata 169.254.0.0/16 link-local range.
Deno.test('BUG-HUNT image-proxy: blocks cloud metadata IP 169.254.169.254 (SSRF)', async () => {
  let fetched = false
  fetchHandler = async () => {
    fetched = true
    return new Response('ami-id', { status: 200, headers: { 'content-type': 'text/plain' } })
  }

  const res = await handler(makeProxyRequest('http://169.254.169.254/latest/meta-data/'))
  assertEquals(res.status, 400)
  assertEquals(fetched, false)
})

// BUG-HUNT: URL.hostname keeps brackets around IPv6 addresses ('[::1]'),
// while isPrivateHost checks `value === '::1'` without brackets, allowing IPv6 loopback SSRF.
Deno.test('BUG-HUNT image-proxy: blocks IPv6 loopback http://[::1]/ (SSRF)', async () => {
  let fetched = false
  fetchHandler = async () => {
    fetched = true
    return new Response('ok', { status: 200, headers: { 'content-type': 'image/png' } })
  }

  const res = await handler(makeProxyRequest('http://[::1]:54321/internal'))
  assertEquals(res.status, 400)
  assertEquals(fetched, false)
})

// BUG-HUNT: Upstream non-image content-type (e.g. text/html) is returned with 200 OK instead of rejected.
Deno.test('BUG-HUNT image-proxy: rejects non-image upstream content-type (text/html)', async () => {
  fetchHandler = async () =>
    new Response('<script>alert(1)</script>', {
      status: 200,
      headers: { 'content-type': 'text/html; charset=utf-8' },
    })

  const res = await handler(makeProxyRequest('https://example.com/not-an-image.html'))
  assertEquals(res.status, 415)
})

// BUG-HUNT: fetch() is called without an AbortSignal timeout, so hung upstreams never time out cleanly.
Deno.test('BUG-HUNT image-proxy: passes AbortSignal timeout to upstream fetch', async () => {
  let receivedSignal: AbortSignal | null | undefined = null
  fetchHandler = async (_input, init) => {
    receivedSignal = init?.signal
    return new Response(new Uint8Array([1, 2, 3]), {
      status: 200,
      headers: { 'content-type': 'image/png' },
    })
  }

  const res = await handler(makeProxyRequest('https://res.cloudinary.com/demo/image/upload/v1/a.png'))
  assertEquals(res.status, 200)
  assertExists(receivedSignal, 'Expected fetch to receive an AbortSignal timeout')
})

Deno.test('image-proxy: falls back to http when https fetch throws TLS/connection error', async () => {
  const bytes = new Uint8Array([0xff, 0xd8, 0xff, 0xe0])
  const attemptedUrls: string[] = []
  fetchHandler = async (input) => {
    const url = String(input)
    attemptedUrls.push(url)
    if (url.startsWith('https://')) {
      throw new TypeError('invalid peer certificate: Expired')
    }
    return new Response(bytes, {
      status: 200,
      headers: { 'content-type': 'image/jpeg' },
    })
  }

  const res = await handler(
    makeProxyRequest('https://wholesaletradingsupplies.com/wp-content/uploads/2020/11/Astral-Cream.jpg'),
  )
  assertEquals(res.status, 200)
  assertEquals(attemptedUrls, [
    'https://wholesaletradingsupplies.com/wp-content/uploads/2020/11/Astral-Cream.jpg',
    'http://wholesaletradingsupplies.com/wp-content/uploads/2020/11/Astral-Cream.jpg',
  ])
})


Deno.test('ASVS-L2 image-proxy: blocks 302 redirect to cloud metadata IP (SSRF)', async () => {
  let fetchedMetadata = false
  fetchHandler = async (input) => {
    const url = String(input)
    if (url.includes('169.254.169.254')) {
      fetchedMetadata = true
      return new Response('secret', { status: 200, headers: { 'content-type': 'image/png' } })
    }
    return new Response(null, {
      status: 302,
      headers: { location: 'http://169.254.169.254/latest/meta-data/' },
    })
  }

  const res = await handler(makeProxyRequest('https://cdn.example.com/redirect.jpg'))
  assertEquals(res.status, 400)
  assertEquals(fetchedMetadata, false)
})

Deno.test('ASVS-L2 image-proxy: blocks image/svg+xml (XSS) and decimal/CGNAT IPs', async () => {
  for (const badHost of ['http://2130706433/a.png', 'http://100.64.0.1/a.png', 'http://0x7f000001/a.png']) {
    const res = await handler(makeProxyRequest(badHost))
    assertEquals(res.status, 400, `Expected 400 for ${badHost}`)
  }

  fetchHandler = async () =>
    new Response('<svg onload="alert(1)"/>', {
      status: 200,
      headers: { 'content-type': 'image/svg+xml' },
    })
  const svgRes = await handler(makeProxyRequest('https://cdn.example.com/icon.svg'))
  assertEquals(svgRes.status, 415)
})

Deno.test('ASVS-L2 image-proxy: enforces HMAC signature when IMAGE_PROXY_HMAC_SECRET is set', async () => {
  Deno.env.set('IMAGE_PROXY_HMAC_SECRET', 'test-proxy-secret')
  try {
    const resMissing = await handler(makeProxyRequest('https://cdn.example.com/a.jpg'))
    assertEquals(resMissing.status, 401)
  } finally {
    Deno.env.delete('IMAGE_PROXY_HMAC_SECRET')
  }
})


Deno.test('ASVS-L2 image-proxy: enforces IMAGE_PROXY_ALLOWED_HOSTS, 15MB cap, and hardening headers', async () => {
  Deno.env.set('IMAGE_PROXY_ALLOWED_HOSTS', 'res.cloudinary.com')
  try {
    const blockedRes = await handler(makeProxyRequest('https://evil.example/a.jpg'))
    assertEquals(blockedRes.status, 403)

    fetchHandler = async () =>
      new Response(new Uint8Array([1, 2, 3]), {
        status: 200,
        headers: { 'content-type': 'image/jpeg', 'content-length': String(20 * 1024 * 1024) },
      })
    const tooLargeRes = await handler(makeProxyRequest('https://res.cloudinary.com/demo/image/upload/a.jpg'))
    assertEquals(tooLargeRes.status, 413)

    fetchHandler = async () =>
      new Response(new Uint8Array([1, 2, 3]), {
        status: 200,
        headers: { 'content-type': 'image/jpeg' },
      })
    const okRes = await handler(makeProxyRequest('https://res.cloudinary.com/demo/image/upload/a.jpg'))
    assertEquals(okRes.status, 200)
    assertEquals(okRes.headers.get('x-content-type-options'), 'nosniff')
    assertEquals(okRes.headers.get('content-security-policy'), "sandbox; default-src 'none'")
  } finally {
    Deno.env.delete('IMAGE_PROXY_ALLOWED_HOSTS')
  }
})

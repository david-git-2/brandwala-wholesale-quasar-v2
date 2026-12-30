import { assertEquals } from 'jsr:@std/assert@1'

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

const mod = await import('./index.ts')
const handler = capturedHandler!
const { parseCloudinaryPublicId } = mod

const DEFAULT_ENV: Record<string, string> = {
  CLOUDINARY_CLOUD_NAME: 'demo-cloud',
  CLOUDINARY_API_KEY: 'api-key-123',
  CLOUDINARY_API_SECRET: 'api-secret-456',
  SUPABASE_URL: 'https://proj.supabase.co',
  SUPABASE_ANON_KEY: 'anon-key-123',
}

function setEnv(overrides: Record<string, string | undefined> = {}) {
  const merged = { ...DEFAULT_ENV, ...overrides }
  for (const [k, v] of Object.entries(merged)) {
    if (v === undefined) {
      Deno.env.delete(k)
    } else {
      Deno.env.set(k, v)
    }
  }
}

function makeRequest(
  body: unknown,
  options: { method?: string; authHeader?: string | null; rawBody?: string } = {},
) {
  const headers = new Headers({ 'content-type': 'application/json' })
  if (options.authHeader !== null) {
    headers.set('Authorization', options.authHeader ?? 'Bearer valid-jwt')
  }
  return new Request('https://proj.supabase.co/functions/v1/cloudinary-delete', {
    method: options.method ?? 'POST',
    headers,
    body:
      options.method === 'GET' || options.method === 'OPTIONS'
        ? undefined
        : (options.rawBody ?? JSON.stringify(body)),
  })
}

Deno.test('cloudinary-delete: OPTIONS returns 200 CORS preflight', async () => {
  setEnv()
  const res = await handler(makeRequest(null, { method: 'OPTIONS', authHeader: null }))
  assertEquals(res.status, 200)
  assertEquals(res.headers.get('access-control-allow-origin'), '*')
})

Deno.test('cloudinary-delete: GET returns 405 Method not allowed', async () => {
  setEnv()
  const res = await handler(makeRequest(null, { method: 'GET' }))
  assertEquals(res.status, 405)
})

Deno.test('cloudinary-delete: missing env returns 500', async () => {
  setEnv({ CLOUDINARY_API_SECRET: undefined })
  const res = await handler(makeRequest({ imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/a.jpg' }))
  assertEquals(res.status, 500)
  const json = await res.json()
  assertEquals(json.error, 'Server configuration missing')
})

Deno.test('cloudinary-delete: missing Authorization header returns 401', async () => {
  setEnv()
  const res = await handler(
    makeRequest(
      { imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/a.jpg' },
      { authHeader: null },
    ),
  )
  assertEquals(res.status, 401)
})

Deno.test('cloudinary-delete: invalid JWT returns 401', async () => {
  setEnv()
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ message: 'Invalid JWT' }), {
        status: 401,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error(`Unexpected fetch: ${url}`)
  }

  const res = await handler(
    makeRequest(
      { imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/a.jpg' },
      { authHeader: 'Bearer bad-jwt' },
    ),
  )
  assertEquals(res.status, 401)
})

Deno.test('cloudinary-delete: invalid JSON body returns 400', async () => {
  setEnv()
  fetchHandler = async () =>
    new Response(JSON.stringify({ id: 'user-1', aud: 'authenticated' }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    })

  const res = await handler(makeRequest(null, { rawBody: '{not-json' }))
  assertEquals(res.status, 400)
  const json = await res.json()
  assertEquals(json.error, 'Invalid JSON body')
})

Deno.test('cloudinary-delete: missing or blank imageUrl returns 400', async () => {
  setEnv()
  fetchHandler = async () =>
    new Response(JSON.stringify({ id: 'user-1', aud: 'authenticated' }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    })

  const resMissing = await handler(makeRequest({}))
  assertEquals(resMissing.status, 400)

  const resBlank = await handler(makeRequest({ imageUrl: '   ' }))
  assertEquals(resBlank.status, 400)
})

Deno.test('cloudinary-delete: non-cloudinary or non-thrift URL returns 400', async () => {
  setEnv()
  fetchHandler = async () =>
    new Response(JSON.stringify({ id: 'user-1', aud: 'authenticated' }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    })

  const nonCloudinary = await handler(
    makeRequest({ imageUrl: 'https://evil.example/demo-cloud/image/upload/v1/thrift_stocks/a.jpg' }),
  )
  assertEquals(nonCloudinary.status, 400)

  const nonThriftFolder = await handler(
    makeRequest({ imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/avatars/user1.jpg' }),
  )
  assertEquals(nonThriftFolder.status, 400)
})

Deno.test('cloudinary-delete: parseCloudinaryPublicId extracts versioned, unversioned, and shipment IDs', () => {
  assertEquals(
    parseCloudinaryPublicId(
      'https://res.cloudinary.com/demo-cloud/image/upload/v1700000000/thrift_stocks/item-1.webp',
    ),
    'thrift_stocks/item-1',
  )
  assertEquals(
    parseCloudinaryPublicId(
      'https://res.cloudinary.com/demo-cloud/image/upload/c_fill,w_400/shipment-42/photo.png',
    ),
    'shipment-42/photo',
  )
  assertEquals(
    parseCloudinaryPublicId(
      'https://res.cloudinary.com/other-cloud/image/upload/v1/thrift_stocks/a.jpg',
      'demo-cloud',
    ),
    null,
  )
})

Deno.test('cloudinary-delete: upstream 200 ok deletes with Basic auth and public_id', async () => {
  setEnv()
  let destroyRequest: { url: string; auth: string | null; body: string } | null = null

  fetchHandler = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ id: 'user-1', email: 'staff@tenant.test', aud: 'authenticated' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/memberships')) {
      return new Response(JSON.stringify({ id: 10 }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url === 'https://api.cloudinary.com/v1_1/demo-cloud/image/destroy') {
      const headers = new Headers(init?.headers)
      destroyRequest = {
        url,
        auth: headers.get('Authorization'),
        body: String(init?.body ?? ''),
      }
      return new Response(JSON.stringify({ result: 'ok' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error(`Unexpected fetch: ${url}`)
  }

  const res = await handler(
    makeRequest({
      imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v17000/thrift-inventory-images/box/img1.jpg',
    }),
  )
  assertEquals(res.status, 200)
  const json = await res.json()
  assertEquals(json, { success: true, result: 'ok' })
  assertEquals(destroyRequest?.auth, `Basic ${btoa('api-key-123:api-secret-456')}`)
  assertEquals(destroyRequest?.body, 'public_id=thrift-inventory-images%2Fbox%2Fimg1')
})

Deno.test('cloudinary-delete: upstream 4xx/5xx returns 502 with details', async () => {
  setEnv()
  for (const upstreamStatus of [400, 401, 503]) {
    fetchHandler = async (input) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (url.includes('/auth/v1/user')) {
        return new Response(JSON.stringify({ id: 'user-1', email: 'staff@tenant.test', aud: 'authenticated' }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      if (url.includes('/rest/v1/memberships')) {
        return new Response(JSON.stringify({ id: 10 }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      return new Response(JSON.stringify({ error: { message: `Upstream ${upstreamStatus}` } }), {
        status: upstreamStatus,
        headers: { 'content-type': 'application/json' },
      })
    }

    const res = await handler(
      makeRequest({
        imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/a.jpg',
      }),
    )
    assertEquals(res.status, 502)
    assertEquals(res.headers.get('content-type'), 'application/problem+json; charset=utf-8')
    const json = await res.json()
    assertEquals(json.type, 'urn:tradeflow:problem:upstream-error')
    assertEquals(json.status, 502)
    assertEquals(json.code, 'UPSTREAM_ERROR')
    assertEquals(json.message, 'Failed to delete image from Cloudinary')
    assertEquals(json.detail, 'Failed to delete image from Cloudinary')
    assertEquals(json.error, 'Failed to delete image from Cloudinary')
    assertEquals(json.details, {
      upstream_status: upstreamStatus,
      upstream_message: `Upstream ${upstreamStatus}`,
      public_id: 'thrift_stocks/a',
    })
    assertEquals(json.publicId, 'thrift_stocks/a')
  }
})

Deno.test('cloudinary-delete: upstream network failure returns 500', async () => {
  setEnv()
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ id: 'user-1', email: 'staff@tenant.test', aud: 'authenticated' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/memberships')) {
      return new Response(JSON.stringify({ id: 10 }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error('ECONNRESET')
  }

  const res = await handler(
    makeRequest({
      imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/a.jpg',
    }),
  )
  assertEquals(res.status, 500)
})

// BUG-HUNT: parseCloudinaryPublicId is called without expectedCloudName in Deno.serve,
// so a URL belonging to a different Cloudinary cloud name still triggers destroy on the server's cloud.
Deno.test('BUG-HUNT cloudinary-delete: rejects URL from mismatched cloud name with 400', async () => {
  setEnv()
  let destroyCalled = false
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ id: 'user-1', aud: 'authenticated' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    destroyCalled = true
    return new Response(JSON.stringify({ result: 'not found' }), { status: 200 })
  }

  const res = await handler(
    makeRequest({
      imageUrl: 'https://res.cloudinary.com/other-tenant-cloud/image/upload/v1/thrift_stocks/a.jpg',
    }),
  )
  assertEquals(res.status, 400)
  assertEquals(destroyCalled, false)
})

Deno.test('ASVS-L2 cloudinary-delete: returns 403 when shipment does not belong to caller tenant', async () => {
  setEnv()
  let destroyCalled = false
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ id: 'user-1', email: 'staff@tenant-a.test', aud: 'authenticated' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/global_shipments')) {
      return new Response(JSON.stringify(null), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    destroyCalled = true
    return new Response(JSON.stringify({ result: 'ok' }), { status: 200 })
  }

  const res = await handler(
    makeRequest({
      imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/shipment-999/item.jpg',
    }),
  )
  assertEquals(res.status, 403)
  assertEquals(destroyCalled, false)
})


Deno.test('ASVS-L2 cloudinary-delete: returns 403 for thrift folder when caller has no active membership', async () => {
  setEnv()
  let destroyCalled = false
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/auth/v1/user')) {
      return new Response(JSON.stringify({ id: 'user-2', email: 'outsider@example.test', aud: 'authenticated' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/memberships')) {
      return new Response(JSON.stringify(null), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    destroyCalled = true
    return new Response(JSON.stringify({ result: 'ok' }), { status: 200 })
  }

  const res = await handler(
    makeRequest({
      imageUrl: 'https://res.cloudinary.com/demo-cloud/image/upload/v1/thrift_stocks/other.jpg',
    }),
  )
  assertEquals(res.status, 403)
  assertEquals(destroyCalled, false)
})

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

// Generate a valid PKCS8 RSA private key once for google-auth-library JWT signing
const keyPair = await crypto.subtle.generateKey(
  {
    name: 'RSASSA-PKCS1-v1_5',
    modulusLength: 2048,
    publicExponent: new Uint8Array([1, 0, 1]),
    hash: 'SHA-256',
  },
  true,
  ['sign', 'verify'],
)
const pkcs8 = await crypto.subtle.exportKey('pkcs8', keyPair.privateKey)
const b64 = btoa(String.fromCharCode(...new Uint8Array(pkcs8)))
const TEST_PRIVATE_KEY =
  '-----BEGIN PRIVATE KEY-----\n' +
  b64.match(/.{1,64}/g)!.join('\n') +
  '\n-----END PRIVATE KEY-----'

const TEST_SERVICE_ACCOUNT = JSON.stringify({
  project_id: 'brandwala-test-proj',
  client_email: 'fcm@brandwala-test-proj.iam.gserviceaccount.com',
  private_key: TEST_PRIVATE_KEY,
})

const SERVICE_ROLE_KEY = 'service-role-secret-key'

function setEnv(overrides: Record<string, string | undefined> = {}) {
  const defaults: Record<string, string> = {
    SUPABASE_URL: 'https://proj.supabase.co',
    SUPABASE_SERVICE_ROLE_KEY: SERVICE_ROLE_KEY,
    FIREBASE_SERVICE_ACCOUNT: TEST_SERVICE_ACCOUNT,
  }
  const merged = { ...defaults, ...overrides }
  for (const [k, v] of Object.entries(merged)) {
    if (v === undefined) Deno.env.delete(k)
    else Deno.env.set(k, v)
  }
}

function makeRequest(
  body: unknown,
  options: { method?: string; authHeader?: string | null; rawBody?: string } = {},
) {
  const headers = new Headers({ 'content-type': 'application/json' })
  if (options.authHeader !== null) {
    headers.set('Authorization', options.authHeader ?? `Bearer ${SERVICE_ROLE_KEY}`)
  }
  return new Request('https://proj.supabase.co/functions/v1/dispatch-notification', {
    method: options.method ?? 'POST',
    headers,
    body:
      options.method === 'GET' || options.method === 'OPTIONS'
        ? undefined
        : (options.rawBody ?? JSON.stringify(body)),
  })
}

Deno.test('dispatch-notification: OPTIONS returns 200 and GET returns 405', async () => {
  setEnv()
  const optRes = await handler(makeRequest(null, { method: 'OPTIONS', authHeader: null }))
  assertEquals(optRes.status, 200)

  const getRes = await handler(makeRequest(null, { method: 'GET' }))
  assertEquals(getRes.status, 405)
})

Deno.test('dispatch-notification: requires exact service_role bearer token (401)', async () => {
  setEnv()
  const missing = await handler(
    makeRequest({ notification_id: 'n1', user_id: 'u1' }, { authHeader: null }),
  )
  assertEquals(missing.status, 401)

  const wrong = await handler(
    makeRequest({ notification_id: 'n1', user_id: 'u1' }, { authHeader: 'Bearer anon-jwt' }),
  )
  assertEquals(wrong.status, 401)
})

Deno.test('dispatch-notification: invalid JSON or missing params returns 400', async () => {
  setEnv()
  const badJson = await handler(makeRequest(null, { rawBody: '{bad' }))
  assertEquals(badJson.status, 400)

  const missingUser = await handler(makeRequest({ notification_id: 'n1' }))
  assertEquals(missingUser.status, 400)

  const missingNotif = await handler(makeRequest({ user_id: 'u1' }))
  assertEquals(missingNotif.status, 400)
})

Deno.test('dispatch-notification: missing/invalid FIREBASE_SERVICE_ACCOUNT returns 503', async () => {
  setEnv({ FIREBASE_SERVICE_ACCOUNT: 'not-json' })
  const res = await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
  assertEquals(res.status, 503)
})

Deno.test('dispatch-notification: notification not found returns 404', async () => {
  setEnv()
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/rest/v1/notifications')) {
      return new Response(JSON.stringify(null), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error(`Unexpected fetch: ${url}`)
  }

  const res = await handler(makeRequest({ notification_id: 'n-missing', user_id: 'u1' }))
  assertEquals(res.status, 404)
})

Deno.test('dispatch-notification: opt-out enforcement skips FCM when channel_push is false or missing', async () => {
  setEnv()
  for (const prefRow of [{ channel_push: false }, null]) {
    let fcmOrOauthCalled = false
    fetchHandler = async (input) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (url.includes('/rest/v1/notifications')) {
        return new Response(
          JSON.stringify({ id: 'n1', title: 'Order Ready', body: 'Ready for pickup', link_path: '/orders/1' }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        )
      }
      if (url.includes('/rest/v1/user_notification_preferences')) {
        return new Response(JSON.stringify(prefRow), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      fcmOrOauthCalled = true
      throw new Error(`Should not call ${url} when opted out`)
    }

    const res = await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
    assertEquals(res.status, 200)
    const json = await res.json()
    assertEquals(json, { success: true, skipped: true, reason: 'channel_push disabled' })
    assertEquals(fcmOrOauthCalled, false)
  }
})

Deno.test('dispatch-notification: skips FCM when user has no push subscriptions', async () => {
  setEnv()
  let fcmCalled = false
  fetchHandler = async (input) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    if (url.includes('/rest/v1/notifications')) {
      return new Response(
        JSON.stringify({ id: 'n1', title: 'Hello', body: null, link_path: null }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('/rest/v1/user_notification_preferences')) {
      return new Response(JSON.stringify({ channel_push: true }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions')) {
      return new Response(JSON.stringify([]), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    fcmCalled = true
    throw new Error(`Unexpected fetch: ${url}`)
  }

  const res = await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
  assertEquals(res.status, 200)
  const json = await res.json()
  assertEquals(json, { success: true, skipped: true, reason: 'no push subscriptions' })
  assertEquals(fcmCalled, false)
})

Deno.test('dispatch-notification: formats FCM v1 payload and logs delivery on success', async () => {
  setEnv()
  let fcmPayload: Record<string, unknown> | null = null
  let fcmAuthHeader: string | null = null
  const deliveryLogs: unknown[] = []
  let updatedLastUsed = false

  fetchHandler = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    const method = init?.method ?? 'GET'
    if (url.includes('/rest/v1/notifications')) {
      return new Response(
        JSON.stringify({
          id: 'n1',
          title: 'Payment Received',
          body: 'BDT 5,000 received',
          link_path: 'https://app.tradeflow.bd/payments/99',
        }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('/rest/v1/user_notification_preferences')) {
      return new Response(JSON.stringify({ channel_push: true }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'GET') {
      return new Response(JSON.stringify([{ id: 'sub-1', fcm_token: 'fcm-tok-1' }]), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'PATCH') {
      updatedLastUsed = true
      return new Response(JSON.stringify([]), { status: 200, headers: { 'content-type': 'application/json' } })
    }
    if (url.includes('/rest/v1/notification_delivery_log') && method === 'POST') {
      deliveryLogs.push(JSON.parse(String(init?.body ?? '{}')))
      return new Response(JSON.stringify([]), { status: 201, headers: { 'content-type': 'application/json' } })
    }
    if (url.includes('oauth2/v4/token') || url.includes('oauth2.googleapis.com/token')) {
      return new Response(
        JSON.stringify({ access_token: 'fcm-access-xyz', token_type: 'Bearer', expires_in: 3600 }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url === 'https://fcm.googleapis.com/v1/projects/brandwala-test-proj/messages:send') {
      fcmAuthHeader = new Headers(init?.headers).get('Authorization')
      fcmPayload = JSON.parse(String(init?.body ?? '{}'))
      return new Response(JSON.stringify({ name: 'projects/brandwala-test-proj/messages/1' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error(`Unexpected fetch: ${method} ${url}`)
  }

  const res = await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
  assertEquals(res.status, 200)
  const json = await res.json()
  assertEquals(json.success, true)
  assertEquals(json.sent_count, 1)
  assertEquals(json.attempted_count, 1)
  assertEquals(fcmAuthHeader, 'Bearer fcm-access-xyz')
  assertExists(fcmPayload)
  assertEquals(fcmPayload, {
    message: {
      token: 'fcm-tok-1',
      notification: {
        title: 'Payment Received',
        body: 'BDT 5,000 received',
      },
      webpush: {
        fcmOptions: {
          link: 'https://app.tradeflow.bd/payments/99',
        },
      },
      data: {
        link_path: 'https://app.tradeflow.bd/payments/99',
      },
    },
  })
  assertEquals(deliveryLogs.length, 1)
  assertEquals(updatedLastUsed, true)
})

Deno.test('dispatch-notification: UNREGISTERED 404 deletes stale token and disables channel_push when 0 remain', async () => {
  setEnv()
  let deletedSub = false
  let disabledChannelPush = false

  fetchHandler = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    const method = init?.method ?? 'GET'
    if (url.includes('/rest/v1/notifications')) {
      return new Response(
        JSON.stringify({ id: 'n1', title: 'Alert', body: null, link_path: null }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('/rest/v1/user_notification_preferences') && method === 'GET') {
      return new Response(JSON.stringify({ channel_push: true }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_notification_preferences') && method === 'PATCH') {
      disabledChannelPush = true
      return new Response(JSON.stringify([]), { status: 200, headers: { 'content-type': 'application/json' } })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'GET') {
      return new Response(JSON.stringify([{ id: 'sub-1', fcm_token: 'stale-tok' }]), {
        status: 200,
        headers: { 'content-type': 'application/json', 'content-range': '0-0/0' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'HEAD') {
      return new Response(null, {
        status: 200,
        headers: { 'content-range': '*/0' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'DELETE') {
      deletedSub = true
      return new Response(JSON.stringify([]), { status: 200, headers: { 'content-type': 'application/json' } })
    }
    if (url.includes('/rest/v1/notification_delivery_log')) {
      return new Response(JSON.stringify([]), { status: 201, headers: { 'content-type': 'application/json' } })
    }
    if (url.includes('oauth2/v4/token') || url.includes('oauth2.googleapis.com/token')) {
      return new Response(
        JSON.stringify({ access_token: 'fcm-access-xyz', token_type: 'Bearer', expires_in: 3600 }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('fcm.googleapis.com')) {
      return new Response(
        JSON.stringify({ error: { code: 404, message: 'Requested entity was not found.', status: 'UNREGISTERED' } }),
        { status: 404, headers: { 'content-type': 'application/json' } },
      )
    }
    throw new Error(`Unexpected fetch: ${method} ${url}`)
  }

  const res = await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
  assertEquals(res.status, 200)
  const json = await res.json()
  assertEquals(json.success, false)
  assertEquals(json.sent_count, 0)
  assertEquals(deletedSub, true)
  assertEquals(disabledChannelPush, true)
})

// BUG-HUNT: FCM v1 requires webpush.fcmOptions.link to be a valid HTTPS URL; passing a relative path
// like '/orders/123' causes FCM to reject the entire push notification with 400 INVALID_ARGUMENT.
Deno.test('BUG-HUNT dispatch-notification: omits webpush.fcmOptions.link when link_path is relative', async () => {
  setEnv()
  let fcmPayload: { message?: { webpush?: unknown; data?: { link_path?: string } } } | null = null

  fetchHandler = async (input, init) => {
    const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
    const method = init?.method ?? 'GET'
    if (url.includes('/rest/v1/notifications')) {
      return new Response(
        JSON.stringify({ id: 'n1', title: 'Relative Link', body: 'Test', link_path: '/orders/123' }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('/rest/v1/user_notification_preferences')) {
      return new Response(JSON.stringify({ channel_push: true }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'GET') {
      return new Response(JSON.stringify([{ id: 'sub-1', fcm_token: 'tok-1' }]), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    if (url.includes('/rest/v1/user_push_subscriptions') && method === 'PATCH') {
      return new Response(JSON.stringify([]), { status: 200 })
    }
    if (url.includes('/rest/v1/notification_delivery_log')) {
      return new Response(JSON.stringify([]), { status: 201 })
    }
    if (url.includes('oauth2/v4/token') || url.includes('oauth2.googleapis.com/token')) {
      return new Response(
        JSON.stringify({ access_token: 'fcm-access-xyz', token_type: 'Bearer', expires_in: 3600 }),
        { status: 200, headers: { 'content-type': 'application/json' } },
      )
    }
    if (url.includes('fcm.googleapis.com')) {
      fcmPayload = JSON.parse(String(init?.body ?? '{}'))
      return new Response(JSON.stringify({ name: 'projects/brandwala-test-proj/messages/1' }), {
        status: 200,
        headers: { 'content-type': 'application/json' },
      })
    }
    throw new Error(`Unexpected fetch: ${method} ${url}`)
  }

  await handler(makeRequest({ notification_id: 'n1', user_id: 'u1' }))
  assertEquals(fcmPayload?.message?.webpush, undefined)
  assertEquals(fcmPayload?.message?.data?.link_path, '/orders/123')
})


Deno.test('ASVS-L2 dispatch-notification: accepts dedicated NOTIFICATION_DISPATCH_SECRET and masks fcm_token in response', async () => {
  setEnv({ NOTIFICATION_DISPATCH_SECRET: 'dedicated-dispatch-secret' })
  try {
    fetchHandler = async (input) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (url.includes('/rest/v1/notifications')) {
        return new Response(
          JSON.stringify({ id: 'n1', title: 'Alert', body: 'Body', link_path: '/app' }),
          { status: 200, headers: { 'content-type': 'application/json' } },
        )
      }
      if (url.includes('/rest/v1/user_notification_preferences')) {
        return new Response(JSON.stringify({ channel_push: true }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      if (url.includes('/rest/v1/user_push_subscriptions')) {
        return new Response(JSON.stringify([{ id: 'sub-1', fcm_token: 'fcm-secret-token-987654' }]), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      if (url.includes('oauth2/v4/token') || url.includes('oauth2.googleapis.com')) {
        return new Response(JSON.stringify({ access_token: 'ya29.test', token_type: 'Bearer', expires_in: 3600 }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      if (url.includes('fcm.googleapis.com')) {
        return new Response(JSON.stringify({ name: 'projects/brandwala-test-proj/messages/1' }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        })
      }
      return new Response(JSON.stringify({}), { status: 200, headers: { 'content-type': 'application/json' } })
    }

    const req = new Request('https://proj.supabase.co/functions/v1/dispatch-notification', {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'X-Dispatch-Secret': 'dedicated-dispatch-secret',
      },
      body: JSON.stringify({ notification_id: 'n1', user_id: 'u1' }),
    })

    const res = await handler(req)
    assertEquals(res.status, 200)
    const json = await res.json()
    assertEquals(json.sent_count, 1)
    assertEquals(json.results[0].token, 'fcm-...7654')
  } finally {
    Deno.env.delete('NOTIFICATION_DISPATCH_SECRET')
  }
})

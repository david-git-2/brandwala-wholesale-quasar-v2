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

await import('./index.ts')
const handler = capturedHandler!

const SERVICE_ROLE_KEY = 'service-role-key-secret'
const WORKER_SECRET = 'dedicated-outbox-worker-secret'

function setEnv(overrides: Record<string, string | undefined> = {}) {
  const defaults: Record<string, string | undefined> = {
    SUPABASE_URL: 'https://proj.supabase.co',
    SUPABASE_SERVICE_ROLE_KEY: SERVICE_ROLE_KEY,
    OUTBOX_WORKER_SECRET: WORKER_SECRET,
  }
  const merged = { ...defaults, ...overrides }
  for (const [k, v] of Object.entries(merged)) {
    if (v === undefined) Deno.env.delete(k)
    else Deno.env.set(k, v)
  }
}

function makeReq(
  body: unknown = { limit: 10 },
  headersInit: Record<string, string> = {},
  method = 'POST',
) {
  const headers = new Headers({ 'content-type': 'application/json', ...headersInit })
  return new Request('https://proj.supabase.co/functions/v1/process-money-outbox', {
    method,
    headers,
    body: method === 'POST' ? JSON.stringify(body) : undefined,
  })
}

Deno.test('process-money-outbox: rejects unauthenticated requests with 401', async () => {
  setEnv()
  const resMissing = await handler(makeReq())
  assertEquals(resMissing.status, 401)

  const resWrong = await handler(makeReq({ limit: 10 }, { Authorization: 'Bearer wrong-secret' }))
  assertEquals(resWrong.status, 401)
})

Deno.test('process-money-outbox: accepts dedicated X-Outbox-Secret header', async () => {
  setEnv()
  fetchHandler = async () =>
    new Response(JSON.stringify({ success: true, processed: 3 }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    })

  const res = await handler(makeReq({ limit: 25 }, { 'X-Outbox-Secret': WORKER_SECRET }))
  assertEquals(res.status, 200)
  const json = await res.json()
  assertEquals(json.processed, 3)
})

Deno.test('process-money-outbox: accepts service_role Bearer token for internal cron', async () => {
  setEnv({ OUTBOX_WORKER_SECRET: undefined })
  fetchHandler = async () =>
    new Response(JSON.stringify({ success: true, processed: 1 }), {
      status: 200,
      headers: { 'content-type': 'application/json' },
    })

  const res = await handler(makeReq({ limit: 10 }, { Authorization: `Bearer ${SERVICE_ROLE_KEY}` }))
  assertEquals(res.status, 200)
})

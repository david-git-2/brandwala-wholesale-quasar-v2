import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'POST, OPTIONS',
  'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
}

function jsonResponse(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'content-type': 'application/json' },
  })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS })
  }

  if (req.method !== 'POST') {
    return jsonResponse({ error: 'method not allowed' }, 405)
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({ error: 'missing Supabase env' }, 500)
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
    return jsonResponse({ success: false, error: error.message }, 500)
  }

  return jsonResponse((data as Record<string, unknown>) ?? { success: false })
})
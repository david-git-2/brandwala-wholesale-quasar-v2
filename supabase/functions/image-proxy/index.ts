const CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, OPTIONS',
  'access-control-allow-headers': '*',
}

const isPrivateHost = (hostname: string) => {
  const value = hostname.trim().toLowerCase().replace(/^\[|\]$/g, '')

  if (
    value === 'localhost' ||
    value === '127.0.0.1' ||
    value === '0.0.0.0' ||
    value === '::1' ||
    value.startsWith('::ffff:') ||
    value.startsWith('fe80:') ||
    value.startsWith('fc') ||
    value.startsWith('fd') ||
    value.endsWith('.local')
  ) {
    return true
  }

  return (
    value.startsWith('10.') ||
    value.startsWith('169.254.') ||
    value.startsWith('192.168.') ||
    value.startsWith('172.16.') ||
    value.startsWith('172.17.') ||
    value.startsWith('172.18.') ||
    value.startsWith('172.19.') ||
    value.startsWith('172.20.') ||
    value.startsWith('172.21.') ||
    value.startsWith('172.22.') ||
    value.startsWith('172.23.') ||
    value.startsWith('172.24.') ||
    value.startsWith('172.25.') ||
    value.startsWith('172.26.') ||
    value.startsWith('172.27.') ||
    value.startsWith('172.28.') ||
    value.startsWith('172.29.') ||
    value.startsWith('172.30.') ||
    value.startsWith('172.31.')
  )
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', {
      status: 200,
      headers: CORS_HEADERS,
    })
  }

  if (request.method !== 'GET') {
    return new Response('Method not allowed', {
      status: 405,
      headers: CORS_HEADERS,
    })
  }

  try {
    const requestUrl = new URL(request.url)
    const rawTarget = requestUrl.searchParams.get('url')

    if (!rawTarget) {
      return new Response('Missing url query parameter', {
        status: 400,
        headers: CORS_HEADERS,
      })
    }

    let targetUrl: URL
    try {
      targetUrl = new URL(rawTarget)
    } catch {
      return new Response('Invalid url query parameter', {
        status: 400,
        headers: CORS_HEADERS,
      })
    }

    if (!['http:', 'https:'].includes(targetUrl.protocol)) {
      return new Response('Unsupported protocol', {
        status: 400,
        headers: CORS_HEADERS,
      })
    }

    if (isPrivateHost(targetUrl.hostname)) {
      return new Response('Private hosts are not allowed', {
        status: 400,
        headers: CORS_HEADERS,
      })
    }

    const fetchUpstream = (url: string) =>
      fetch(url, {
        method: 'GET',
        signal: AbortSignal.timeout(10_000),
        headers: {
          accept: 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
          'accept-language': 'en-GB,en;q=0.9',
          'user-agent':
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        },
      })

    let upstream: Response
    try {
      upstream = await fetchUpstream(targetUrl.toString())
    } catch (err) {
      if (
        targetUrl.protocol === 'https:' &&
        !(err instanceof DOMException && err.name === 'AbortError')
      ) {
        const httpUrl = new URL(targetUrl.toString())
        httpUrl.protocol = 'http:'
        upstream = await fetchUpstream(httpUrl.toString())
      } else {
        throw err
      }
    }

    if (!upstream.ok || !upstream.body) {
      return new Response(`Upstream request failed: ${upstream.status}`, {
        status: 502,
        headers: CORS_HEADERS,
      })
    }

    const contentType = upstream.headers.get('content-type') ?? ''
    if (!contentType.toLowerCase().startsWith('image/')) {
      await upstream.body.cancel()
      return new Response('Unsupported upstream content type', {
        status: 415,
        headers: CORS_HEADERS,
      })
    }

    return new Response(upstream.body, {
      status: 200,
      headers: {
        ...CORS_HEADERS,
        'content-type': contentType,
        'cache-control': 'public, max-age=86400',
      },
    })
  } catch {
    return new Response('Unexpected proxy error', {
      status: 500,
      headers: CORS_HEADERS,
    })
  }
})

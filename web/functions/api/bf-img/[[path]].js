const UPSTREAM_BASE = 'https://orderlink.brandfactory.co.uk/img/p/';
const SAFE_SEGMENT = /^[A-Za-z0-9._-]+$/;

/**
 * Cloudflare Pages Function: proxy Brand Factory product images so the browser
 * does not get blocked by Brand Factory's `Cross-Origin-Resource-Policy: same-origin` header.
 * Cached at Cloudflare's edge (0 MB Supabase Storage).
 *
 * @param {{ request: Request, params: { path?: string | string[] } }} context
 */
export async function onRequest(context) {
  const { request, params } = context;
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method Not Allowed', { status: 405 });
  }

  const rawParts = Array.isArray(params.path)
    ? params.path
    : typeof params.path === 'string' && params.path.length > 0
      ? params.path.split('/')
      : [];

  if (rawParts.length === 0 || rawParts.some((part) => !SAFE_SEGMENT.test(part) || part === '.' || part === '..')) {
    return new Response('Not Found', { status: 404 });
  }

  const reqUrl = new URL(request.url);
  const upstreamUrl = `${UPSTREAM_BASE}${rawParts.join('/')}${reqUrl.search}`;

  const upstreamResp = await fetch(upstreamUrl, {
    method: request.method,
    headers: {
      Accept: request.headers.get('Accept') || 'image/webp,image/*,*/*;q=0.8',
    },
    cf: {
      cacheEverything: true,
      cacheTtl: 31536000,
    },
  });

  if (!upstreamResp.ok) {
    return new Response(null, { status: upstreamResp.status });
  }

  const headers = new Headers();
  const contentType = upstreamResp.headers.get('Content-Type');
  if (contentType) headers.set('Content-Type', contentType);
  const contentLength = upstreamResp.headers.get('Content-Length');
  if (contentLength) headers.set('Content-Length', contentLength);
  headers.set('Cache-Control', 'public, max-age=31536000, immutable');
  headers.set('Cross-Origin-Resource-Policy', 'cross-origin');
  headers.set('X-Content-Type-Options', 'nosniff');

  return new Response(request.method === 'HEAD' ? null : upstreamResp.body, {
    status: upstreamResp.status,
    headers,
  });
}

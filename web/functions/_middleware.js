/**
 * Cloudflare Pages middleware: inject Open Graph tags for login URLs when link-preview crawlers visit.
 * Copy strings: keep in sync with web/src/modules/workspace/submodules/auth/loginOgMeta.ts
 */

/** @typedef {'platform' | 'app' | 'shop' | 'investor' | 'proxy'} LoginOgKind */

/** @type {Record<LoginOgKind, { title: string, description: string }>} */
const LOGIN_OG_COPY = {
  platform: {
    title: 'Platform login — TradeFlow BD',
    description: 'Sign in to govern the platform. Superadmin access only.',
  },
  app: {
    title: 'App login — TradeFlow BD',
    description: 'Sign in to run your business. Warehouse, bills, and operations.',
  },
  shop: {
    title: 'Shop login — TradeFlow BD',
    description: 'Sign in to your wholesale store. Use the link from your supplier.',
  },
  investor: {
    title: 'Investor portal — TradeFlow BD',
    description: 'Sign in to see your portfolio.',
  },
  proxy: {
    title: 'Proxy portal — TradeFlow BD',
    description: 'Sign in to place proxy purchases for this company.',
  },
};

const BOT_UA =
  /facebookexternalhit|facebot|twitterbot|slackbot|whatsapp|linkedinbot|discordbot|telegrambot|applebot|bingpreview/i;

const OG_IMAGE_PATH = '/brand/og-login.png';

/**
 * @param {string} pathname
 * @returns {LoginOgKind | null}
 */
function matchLoginKind(pathname) {
  const path = (pathname || '/').replace(/\/+$/, '') || '/';

  if (path === '/platform/login') return 'platform';
  if (path === '/app/login') return 'app';
  if (path === '/investor/login') return 'investor';
  if (/^\/shop\/[^/]+(?:\/(?:catalog|stock|dropship))?\/login$/.test(path)) return 'shop';
  if (/^\/[^/]+\/proxy\/login$/.test(path)) return 'proxy';

  return null;
}

/**
 * @param {string} html
 * @param {{ title: string, description: string, url: string, imageUrl: string }} meta
 */
function injectOgIntoHtml(html, meta) {
  let out = html;

  out = out.replace(/<title>[^<]*<\/title>/i, `<title>${escapeHtml(meta.title)}</title>`);

  out = upsertMetaInHtml(
    out,
    'meta[name="description"]',
    `<meta name="description" content="${escapeAttr(meta.description)}">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[property="og:title"]',
    `<meta property="og:title" content="${escapeAttr(meta.title)}">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[property="og:description"]',
    `<meta property="og:description" content="${escapeAttr(meta.description)}">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[property="og:type"]',
    `<meta property="og:type" content="website">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[property="og:url"]',
    `<meta property="og:url" content="${escapeAttr(meta.url)}">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[property="og:image"]',
    `<meta property="og:image" content="${escapeAttr(meta.imageUrl)}">`,
  );
  out = upsertMetaInHtml(
    out,
    'meta[name="twitter:card"]',
    `<meta name="twitter:card" content="summary_large_image">`,
  );

  return out;
}

/**
 * @param {string} html
 * @param {string} selectorFragment
 * @param {string} tag
 */
function upsertMetaInHtml(html, selectorFragment, tag) {
  const attr = selectorFragment.replace('meta[', '').replace(']', '').replace(/"/g, '');
  const [key, value] = attr.split('=');
  const re = value
    ? new RegExp(`<meta[^>]*${escapeRegex(key)}=["']${escapeRegex(value)}["'][^>]*>`, 'i')
    : new RegExp(`<meta[^>]*${escapeRegex(key)}[^>]*>`, 'i');
  if (re.test(html)) {
    return html.replace(re, tag);
  }
  return html.replace(/<\/head>/i, `    ${tag}\n  </head>`);
}

/**
 * @param {string} value
 */
function escapeHtml(value) {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

/**
 * @param {string} value
 */
function escapeAttr(value) {
  return value
    .replace(/&/g, '&amp;')
    .replace(/"/g, '&quot;');
}

/**
 * @param {string} value
 */
function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/** @param {{ request: Request, next: () => Promise<Response>, env: object }} context */
export async function onRequest(context) {
  const { request, next } = context;
  const url = new URL(request.url);
  const kind = matchLoginKind(url.pathname);
  const userAgent = request.headers.get('User-Agent') || '';

  const acceptsHtml =
    request.method === 'GET' &&
    (request.headers.get('Accept') || '').includes('text/html');

  if (!kind || !BOT_UA.test(userAgent) || !acceptsHtml) {
    return next();
  }

  const response = await next();

  const contentType = response.headers.get('Content-Type') || '';
  if (!contentType.includes('text/html')) {
    return response;
  }

  const copy = LOGIN_OG_COPY[kind];
  const html = await response.text();
  const pageUrl = `${url.origin}${url.pathname}`;
  const imageUrl = `${url.origin}${OG_IMAGE_PATH}`;

  const body = injectOgIntoHtml(html, {
    title: copy.title,
    description: copy.description,
    url: pageUrl,
    imageUrl,
  });

  const headers = new Headers(response.headers);
  headers.set('Content-Type', 'text/html; charset=utf-8');
  headers.delete('Content-Length');

  return new Response(body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}
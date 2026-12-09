export type LoginOgKind = 'platform' | 'app' | 'shop' | 'investor' | 'proxy';

export type LoginOgMeta = {
  kind: LoginOgKind;
  title: string;
  description: string;
};

/** Keep in sync with web/functions/_middleware.js LOGIN_OG_COPY */
export const LOGIN_OG_BY_KIND: Record<LoginOgKind, LoginOgMeta> = {
  platform: {
    kind: 'platform',
    title: 'Platform login — TradeFlow BD',
    description: 'Sign in to govern the platform. Superadmin access only.',
  },
  app: {
    kind: 'app',
    title: 'App login — TradeFlow BD',
    description: 'Sign in to run your business. Warehouse, bills, and operations.',
  },
  shop: {
    kind: 'shop',
    title: 'Shop login — TradeFlow BD',
    description: 'Sign in to your wholesale store. Use the link from your supplier.',
  },
  investor: {
    kind: 'investor',
    title: 'Investor portal — TradeFlow BD',
    description: 'Sign in to see your portfolio.',
  },
  proxy: {
    kind: 'proxy',
    title: 'Proxy portal — TradeFlow BD',
    description: 'Sign in to place proxy purchases for this company.',
  },
};

function normalizePathname(pathname: string): string {
  const trimmed = pathname.replace(/\/+$/, '') || '/';
  if (trimmed.startsWith('/#')) {
    return trimmed.slice(1) || '/';
  }
  return trimmed;
}

/**
 * Detect login URL for Open Graph (mirrors splash scope rules in web/index.html).
 */
export function matchLoginOg(pathname: string): LoginOgMeta | null {
  const path = normalizePathname(pathname);

  if (path === '/platform/login') {
    return LOGIN_OG_BY_KIND.platform;
  }
  if (path === '/app/login') {
    return LOGIN_OG_BY_KIND.app;
  }
  if (path === '/investor/login') {
    return LOGIN_OG_BY_KIND.investor;
  }
  if (/^\/shop\/[^/]+(?:\/(?:catalog|stock|dropship))?\/login$/.test(path)) {
    return LOGIN_OG_BY_KIND.shop;
  }
  if (/^\/[^/]+\/proxy\/login$/.test(path)) {
    return LOGIN_OG_BY_KIND.proxy;
  }

  return null;
}

export const LOGIN_OG_IMAGE_PATH = '/brand/og-login.png';

export function applyLoginOgMeta(meta: LoginOgMeta, pageUrl?: string): void {
  const url = pageUrl ?? `${window.location.origin}${window.location.pathname}`;
  const imageUrl = `${window.location.origin}${LOGIN_OG_IMAGE_PATH}`;

  document.title = meta.title;
  upsertMeta('meta[name="description"]', { name: 'description', content: meta.description });
  upsertMeta('meta[property="og:title"]', { property: 'og:title', content: meta.title });
  upsertMeta('meta[property="og:description"]', {
    property: 'og:description',
    content: meta.description,
  });
  upsertMeta('meta[property="og:type"]', { property: 'og:type', content: 'website' });
  upsertMeta('meta[property="og:url"]', { property: 'og:url', content: url });
  upsertMeta('meta[property="og:image"]', { property: 'og:image', content: imageUrl });
  upsertMeta('meta[property="og:image:secure_url"]', {
    property: 'og:image:secure_url',
    content: imageUrl,
  });
  upsertMeta('meta[name="twitter:card"]', {
    name: 'twitter:card',
    content: 'summary_large_image',
  });
  upsertMeta('meta[name="twitter:image"]', { name: 'twitter:image', content: imageUrl });
}

const META_IDS: Record<string, string> = {
  'meta[name="description"]': 'tf-meta-description',
  'meta[property="og:title"]': 'tf-meta-og-title',
  'meta[property="og:description"]': 'tf-meta-og-description',
  'meta[property="og:type"]': 'tf-meta-og-type',
  'meta[property="og:url"]': 'tf-meta-og-url',
  'meta[property="og:image"]': 'tf-meta-og-image',
  'meta[property="og:image:secure_url"]': 'tf-meta-og-image-secure',
  'meta[name="twitter:card"]': 'tf-meta-twitter-card',
  'meta[name="twitter:image"]': 'tf-meta-twitter-image',
};

function upsertMeta(selector: string, attrs: Record<string, string>) {
  const id = META_IDS[selector];
  let el = (id ? document.getElementById(id) : null) as HTMLMetaElement | null;
  if (!el) {
    el = document.head.querySelector(selector) as HTMLMetaElement | null;
  }
  if (!el) {
    el = document.createElement('meta');
    if (id) el.id = id;
    document.head.appendChild(el);
  }
  Object.entries(attrs).forEach(([key, value]) => {
    el!.setAttribute(key, value);
  });
}
const BF_IMAGE_ORIGIN_PREFIX = 'https://orderlink.brandfactory.co.uk/img/p/';

/**
 * Rewrite external product image URLs whose origin sends
 * `Cross-Origin-Resource-Policy: same-origin` to our same-origin
 * `/api/bf-img/...` proxy (Cloudflare Pages Function in prod, Vite proxy in dev).
 */
export function resolveProductImageUrl(url: string | null | undefined): string {
  const trimmed = typeof url === 'string' ? url.trim() : '';
  if (!trimmed) return '';
  if (trimmed.startsWith(BF_IMAGE_ORIGIN_PREFIX)) {
    return `/api/bf-img/${trimmed.slice(BF_IMAGE_ORIGIN_PREFIX.length)}`;
  }
  return trimmed;
}

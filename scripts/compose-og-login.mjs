import { writeFileSync } from 'node:fs';
import { join } from 'node:path';

/** Run: npx -p sharp node scripts/compose-og-login.mjs */
import sharp from 'sharp';

const ROOT = new URL('../web/public/brand/', import.meta.url).pathname;
const OUT = join(ROOT, 'og-login.png');
const W = 1200;
const H = 630;

const canvas = sharp({
  create: {
    width: W,
    height: H,
    channels: 4,
    background: { r: 244, g: 246, b: 248, alpha: 1 },
  },
});

const bg = await sharp(join(ROOT, 'login-bg.webp'))
  .resize(W, H, { fit: 'cover', position: 'centre' })
  .ensureAlpha()
  .linear(0.55, 40)
  .png()
  .toBuffer();

const mark = await sharp(join(ROOT, 'logo-mark-light.png'))
  .resize(156, 156, { fit: 'contain' })
  .png()
  .toBuffer();

const wordSvg = Buffer.from(`<svg width="1200" height="120" xmlns="http://www.w3.org/2000/svg">
  <text x="600" y="52" text-anchor="middle" font-family="IBM Plex Sans, Helvetica, Arial, sans-serif" font-size="42" font-weight="700" fill="#0f172a">TradeFlow<tspan fill="#1f2937">BD</tspan></text>
  <text x="600" y="92" text-anchor="middle" font-family="IBM Plex Sans, Helvetica, Arial, sans-serif" font-size="22" font-weight="500" fill="#64748b">B2B commerce platform</text>
</svg>`);

const composed = await canvas
  .composite([
    { input: bg, blend: 'multiply', top: 0, left: 0 },
    { input: mark, top: Math.round(H * 0.28), left: Math.round((W - 156) / 2) },
    { input: wordSvg, top: Math.round(H * 0.28) + 170, left: 0 },
  ])
  .png()
  .toBuffer();

writeFileSync(OUT, composed);
console.log(`Wrote ${OUT}`);
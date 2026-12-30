// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { generateCode128SvgMarkup, generateQrSvgMarkup } from './barcodeSvgExport';

describe('barcodeSvgExport', () => {
  it('generates valid SVG markup for Code 128 stock SKU', () => {
    const svg = generateCode128SvgMarkup('S104-P552-BDM-891');
    expect(svg).toContain('<svg');
    expect(svg).toContain('<rect');
  });

  it('returns empty string for blank Code 128 input', () => {
    expect(generateCode128SvgMarkup('   ')).toBe('');
  });

  it('generates valid SVG markup for QR stock SKU', async () => {
    const svg = await generateQrSvgMarkup('S104-P552-BDM-891');
    expect(svg).toContain('<svg');
    expect(svg).toContain('<path');
  });

  it('returns empty string for blank QR input', async () => {
    expect(await generateQrSvgMarkup('   ')).toBe('');
  });
});

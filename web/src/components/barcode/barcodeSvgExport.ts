import JsBarcode from 'jsbarcode';
import QRCode from 'qrcode';

export interface Code128SvgOptions {
  width?: number;
  height?: number;
  margin?: number;
  displayValue?: boolean;
  fontSize?: number;
  lineColor?: string;
  background?: string;
}

export interface QrSvgOptions {
  margin?: number;
  errorCorrectionLevel?: 'L' | 'M' | 'Q' | 'H';
  darkColor?: string;
  lightColor?: string;
}

/**
 * Render an ISO/IEC 15417 Code 128 barcode into an SVG DOM element.
 */
export function renderCode128ToSvgElement(
  svgEl: SVGElement,
  value: string,
  options: Code128SvgOptions = {},
): boolean {
  const clean = value.trim();
  if (!clean) {
    svgEl.innerHTML = '';
    return false;
  }

  try {
    JsBarcode(svgEl, clean, {
      format: 'CODE128',
      lineColor: options.lineColor ?? '#000000',
      background: options.background ?? '#ffffff',
      width: options.width ?? 1.5,
      height: options.height ?? 42,
      displayValue: options.displayValue ?? false,
      fontSize: options.fontSize ?? 11,
      margin: options.margin ?? 6,
    });
    return true;
  } catch (err) {
    console.error('Code 128 rendering error:', err);
    svgEl.innerHTML = '';
    return false;
  }
}

/**
 * Generate standalone ISO/IEC 15417 Code 128 SVG markup for printing/export.
 */
export function generateCode128SvgMarkup(
  value: string,
  options: Code128SvgOptions = {},
): string {
  if (typeof document === 'undefined') return '';
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  const ok = renderCode128ToSvgElement(svg, value, options);
  if (!ok) return '';
  svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
  return svg.outerHTML;
}

/**
 * Generate standalone ISO/IEC 18004 QR code SVG markup.
 */
export async function generateQrSvgMarkup(
  value: string,
  options: QrSvgOptions = {},
): Promise<string> {
  const clean = value.trim();
  if (!clean) return '';

  return QRCode.toString(clean, {
    type: 'svg',
    margin: options.margin ?? 1,
    errorCorrectionLevel: options.errorCorrectionLevel ?? 'M',
    color: {
      dark: options.darkColor ?? '#000000',
      light: options.lightColor ?? '#ffffff',
    },
  });
}

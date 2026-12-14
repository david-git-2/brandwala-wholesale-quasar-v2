export type ShipmentItemsMarkdownRow = {
  sl: number;
  name: string;
  price: number;
  quantity: number;
  /** Line gross weight in kg */
  weightKg: number;
};

const escapeMdCell = (value: string): string =>
  value.replace(/\|/g, '\\|').replace(/\r?\n/g, ' ').trim();

const fmt = (n: number, digits = 2): string => {
  if (!Number.isFinite(n)) return '0';
  return n.toFixed(digits);
};

export function buildShipmentItemsMarkdownTable(
  rows: ShipmentItemsMarkdownRow[],
  options?: { purchaseSymbol?: string },
): string {
  const purchaseSym = options?.purchaseSymbol?.trim() || '';

  const header = [
    'SL',
    'Name',
    `Price${purchaseSym ? ` (${purchaseSym})` : ''}`,
    'Qty',
    'Weight (kg)',
  ];

  const lines: string[] = [
    `# Shipment items`,
    '',
    `| ${header.join(' | ')} |`,
    `| ${header.map(() => '---').join(' | ')} |`,
  ];

  for (const row of rows) {
    lines.push(
      `| ${row.sl} | ${escapeMdCell(row.name)} | ${fmt(row.price)} | ${row.quantity} | ${fmt(row.weightKg, 3)} |`,
    );
  }

  return lines.join('\n');
}
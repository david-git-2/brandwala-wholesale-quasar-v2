export function pbcItemQtyPriceError(input: {
  quantity?: unknown;
  price_gbp?: unknown;
}): string | null {
  if (input.quantity !== undefined && input.quantity !== null) {
    const quantity = Number(input.quantity);
    if (!Number.isFinite(quantity) || quantity <= 0) {
      return 'Quantity must be at least 1.';
    }
  }

  if (input.price_gbp !== undefined && input.price_gbp !== null && input.price_gbp !== '') {
    const price = Number(input.price_gbp);
    if (!Number.isFinite(price) || price < 0) {
      return 'Price cannot be negative.';
    }
  }

  return null;
}

export function assertPbcItemQtyAndPrice(input: {
  quantity?: unknown;
  price_gbp?: unknown;
}): void {
  const message = pbcItemQtyPriceError(input);
  if (message) throw new Error(message);
}

import { computed } from 'vue';
import {
  registerCurrencyMetadata,
  SETTLEMENT_CURRENCY_SYMBOL,
} from 'src/utils/currency';
import { useMoneyKernelCurrenciesQuery } from './useMoneyKernelCurrenciesQuery';

export function useCurrencySymbolMap() {
  const currenciesQuery = useMoneyKernelCurrenciesQuery();

  const currencySymbolMap = computed(() => {
    const rows = currenciesQuery.data.value ?? [];
    if (rows.length > 0) {
      registerCurrencyMetadata(rows);
    }
    const map = new Map<string, string>(Object.entries(SETTLEMENT_CURRENCY_SYMBOL));
    for (const row of rows) {
      const code = row.code?.trim().toUpperCase();
      if (!code) continue;
      const symbol = row.symbol?.trim();
      if (symbol && symbol.toUpperCase() !== code) map.set(code, symbol);
    }
    return map;
  });

  return { currencySymbolMap };
}

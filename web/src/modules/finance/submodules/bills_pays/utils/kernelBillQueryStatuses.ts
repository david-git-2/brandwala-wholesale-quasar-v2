/** Kernel `money_kernel.bills.status` values for desk invoice-status filters. */
export function kernelBillQueryStatusesForDeskInvoiceStatus(
  invoiceStatus?: string | null,
): string[] | undefined {
  if (invoiceStatus === 'issued') {
    return ['issued', 'partial'];
  }
  if (invoiceStatus === 'draft') {
    return ['draft'];
  }
  if (invoiceStatus === 'voided') {
    return ['voided'];
  }
  if (invoiceStatus) {
    return [invoiceStatus];
  }
  return undefined;
}

/** Desk list uses `issued` for open/posted bills regardless of kernel payment lifecycle. */
export function deskInvoiceStatusFromKernelStatus(status: string): string {
  if (status === 'draft' || status === 'voided') {
    return status;
  }
  if (
    status === 'partial' ||
    status === 'partially_paid' ||
    status === 'issued' ||
    status === 'paid' ||
    status === 'written_off'
  ) {
    return 'issued';
  }
  return status;
}
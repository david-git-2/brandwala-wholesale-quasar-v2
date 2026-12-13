import { describe, expect, it } from 'vitest';
import {
  deskInvoiceStatusFromKernelStatus,
  kernelBillQueryStatusesForDeskInvoiceStatus,
} from '../kernelBillQueryStatuses';

describe('kernelBillQueryStatusesForDeskInvoiceStatus', () => {
  it('maps issued desk filter to kernel issued and partial', () => {
    expect(kernelBillQueryStatusesForDeskInvoiceStatus('issued')).toEqual(['issued', 'partial']);
  });

  it('does not send legacy partially_paid to rpc_query_bills', () => {
    const statuses = kernelBillQueryStatusesForDeskInvoiceStatus('issued');
    expect(statuses).not.toContain('partially_paid');
  });
});

describe('deskInvoiceStatusFromKernelStatus', () => {
  it('normalizes kernel partial to desk issued', () => {
    expect(deskInvoiceStatusFromKernelStatus('partial')).toBe('issued');
  });
});
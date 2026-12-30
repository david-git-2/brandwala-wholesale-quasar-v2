import { beforeEach, describe, expect, it, vi } from 'vitest';

const { notifyCreateMock, dialogCreateMock } = vi.hoisted(() => ({
  notifyCreateMock: vi.fn<(opts?: Record<string, unknown>) => () => void>(() => vi.fn()),
  dialogCreateMock: vi.fn<(opts?: Record<string, unknown>) => unknown>(() => ({
    onOk: vi.fn().mockReturnThis(),
    onCancel: vi.fn().mockReturnThis(),
    onDismiss: vi.fn().mockReturnThis(),
  })),
}));

vi.mock('quasar', () => ({
  Notify: { create: notifyCreateMock },
  Dialog: { create: dialogCreateMock },
  Screen: { lt: { sm: false } },
}));

import {
  handleApiFailure,
  parseSupabaseError,
  showProblemNotification,
} from 'src/utils/appFeedback';
import {
  formatProblemDetailsSummary,
  isIdempotencyConflict,
  isPermissionError,
  isRetryableRpcError,
  isValidationError,
  normalizeRpcError,
} from 'src/utils/rpcError';
import { notify } from 'src/utils/tfNotify';

describe('RFC 9457 / Uniform RPC Error Contract', () => {
  beforeEach(() => {
    notifyCreateMock.mockClear();
    dialogCreateMock.mockClear();
  });

  describe('normalizeRpcError', () => {
    it('parses Postgres raise_rpc_problem exceptions (PostgREST code + JSON details + hint)', () => {
      const pgError = {
        code: '23505',
        message: 'Duplicate key pay-99',
        hint: 'IDEMPOTENCY_CONFLICT',
        details: JSON.stringify({
          type: 'urn:tradeflow:problem:idempotency-conflict',
          title: 'Idempotency conflict',
          status: 409,
          detail: 'Duplicate key pay-99',
          code: 'IDEMPOTENCY_CONFLICT',
          message: 'Duplicate key pay-99',
          details: { idempotency_key: 'pay-99', entity: 'pays' },
        }),
      };

      const problem = normalizeRpcError(pgError);
      expect(problem).toEqual({
        type: 'urn:tradeflow:problem:idempotency-conflict',
        title: 'Idempotency conflict',
        status: 409,
        detail: 'Duplicate key pay-99',
        code: 'IDEMPOTENCY_CONFLICT',
        message: 'Duplicate key pay-99',
        details: { idempotency_key: 'pay-99', entity: 'pays' },
        pgCode: '23505',
      });
      expect(isIdempotencyConflict(pgError)).toBe(true);
      expect(isRetryableRpcError(pgError)).toBe(false);
    });

    it('parses Edge Function RFC 9457 Problem Details payloads directly', () => {
      const edgeError = {
        success: false,
        type: 'urn:tradeflow:problem:validation-failed',
        title: 'Validation failed',
        status: 400,
        detail: 'imageUrl is required',
        instance: '/functions/v1/cloudinary-delete',
        code: 'VALIDATION_FAILED',
        message: 'imageUrl is required',
        details: { field: 'imageUrl' },
        error: 'imageUrl is required',
      };

      const problem = normalizeRpcError(edgeError);
      expect(problem).toEqual({
        type: 'urn:tradeflow:problem:validation-failed',
        title: 'Validation failed',
        status: 400,
        detail: 'imageUrl is required',
        instance: '/functions/v1/cloudinary-delete',
        code: 'VALIDATION_FAILED',
        message: 'imageUrl is required',
        details: { field: 'imageUrl' },
      });
      expect(isValidationError(edgeError)).toBe(true);
      expect(isRetryableRpcError(edgeError)).toBe(false);
    });

    it('classifies raw Postgres RLS/permission errors (42501) as PERMISSION_DENIED', () => {
      const rlsError = {
        code: '42501',
        message: 'new row violates row-level security policy for table "bills"',
      };

      const problem = normalizeRpcError(rlsError);
      expect(problem.code).toBe('PERMISSION_DENIED');
      expect(problem.status).toBe(403);
      expect(problem.message).toBe('You do not have permission to perform this action.');
      expect(problem.pgCode).toBe('42501');
      expect(isPermissionError(rlsError)).toBe(true);
    });

    it('distinguishes idempotency unique violations from generic unique conflicts (23505)', () => {
      const idemErr = {
        code: '23505',
        message: 'duplicate key value violates unique constraint "pays_tenant_idempotency_uidx"',
      };
      const genericErr = {
        code: '23505',
        message: 'duplicate key value violates unique constraint "profiles_email_uidx"',
      };

      expect(normalizeRpcError(idemErr).code).toBe('IDEMPOTENCY_CONFLICT');
      expect(normalizeRpcError(idemErr).message).toBe('This request was already processed.');

      expect(normalizeRpcError(genericErr).code).toBe('CONFLICT');
      expect(normalizeRpcError(genericErr).message).toBe(
        'This record already exists or was modified concurrently.',
      );
    });

    it('maps validation SQLSTATEs (22023) and preserves safe user messages', () => {
      const validationErr = {
        code: '22023',
        message: 'Profit rate must be zero or greater',
      };

      const problem = normalizeRpcError(validationErr);
      expect(problem.code).toBe('VALIDATION_FAILED');
      expect(problem.status).toBe(400);
      expect(problem.message).toBe('Profit rate must be zero or greater');
    });

    it('sanitizes raw SQL syntax/relation errors and falls back cleanly', () => {
      const rawSqlErr = {
        code: '42P01',
        message: 'relation "public.missing_table" does not exist',
      };

      const problem = normalizeRpcError(rawSqlErr, 'Unable to load bills.');
      expect(problem.code).toBe('INTERNAL_ERROR');
      expect(problem.message).toBe('Unable to load bills.');
      expect(isRetryableRpcError(rawSqlErr)).toBe(true);
    });

    it('formats concise diagnostic summaries', () => {
      const problem = normalizeRpcError({
        code: '42501',
        message: 'Not allowed for tenant 7',
      });
      expect(formatProblemDetailsSummary(problem)).toContain('[PERMISSION_DENIED]');
      expect(formatProblemDetailsSummary(problem)).toContain('SQLSTATE: 42501');
    });
  });

  describe('appFeedback and tfNotify integration', () => {
    it('parseSupabaseError returns normalized message for RFC 9457 & raw Postgres errors', () => {
      expect(
        parseSupabaseError({
          code: '42501',
          message: 'new row violates row-level security policy',
        }),
      ).toBe('You do not have permission to perform this action.');

      expect(
        parseSupabaseError({
          code: '22023',
          message: 'Comment body is required',
        }),
      ).toBe('Comment body is required');
    });

    it('handleApiFailure renders standardized rpc_problem_json envelopes in dialog', () => {
      handleApiFailure({
        success: false,
        type: 'urn:tradeflow:problem:validation-failed',
        title: 'Validation failed',
        status: 400,
        detail: 'Amount must be positive',
        code: 'VALIDATION_FAILED',
        message: 'Amount must be positive',
        details: { field: 'amount' },
        error: 'Amount must be positive',
      });

      expect(dialogCreateMock).toHaveBeenCalledWith(
        expect.objectContaining({
          title: 'Request failed',
          message: 'Amount must be positive',
        }),
      );
    });

    it('notify.problem renders IDEMPOTENCY_CONFLICT as warning and hides Retry for non-retryable errors', () => {
      const retry = vi.fn();
      const problem = notify.problem(
        {
          code: 'IDEMPOTENCY_CONFLICT',
          message: 'Payment already posted',
        },
        { retry },
      );

      expect(problem.code).toBe('IDEMPOTENCY_CONFLICT');
      expect(notifyCreateMock).toHaveBeenCalledTimes(1);
      const callArg = notifyCreateMock.mock.calls[0]?.[0] as unknown as {
        classes: string;
        message: string;
        actions: Array<{ label?: string }>;
      };
      expect(callArg.classes).toContain('tf-notify--warning');
      expect(callArg.message).toBe('Payment already posted');
      expect(callArg.actions.some((a) => a.label === 'Retry')).toBe(false);
    });

    it('showProblemNotification attaches Retry action for retryable upstream/503 errors', () => {
      const retry = vi.fn();
      const problem = showProblemNotification(
        {
          code: 'UPSTREAM_ERROR',
          message: 'Cloudinary unreachable',
        },
        { retry },
      );

      expect(problem.code).toBe('UPSTREAM_ERROR');
      expect(notifyCreateMock).toHaveBeenCalledTimes(1);
      const callArg = notifyCreateMock.mock.calls[0]?.[0] as unknown as {
        classes: string;
        actions: Array<{ label?: string }>;
      };
      expect(callArg.classes).toContain('tf-notify--error');
      expect(callArg.actions.some((a) => a.label === 'Retry')).toBe(true);
    });
  });
});

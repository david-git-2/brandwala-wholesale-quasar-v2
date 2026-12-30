import { Dialog } from 'quasar';

import {
  DEFAULT_RPC_ERROR_MESSAGE,
  formatProblemDetailsSummary,
  isIdempotencyConflict,
  isPermissionError,
  isRetryableRpcError,
  isValidationError,
  normalizeRpcError,
  type ProblemDetails,
  type RpcErrorCode,
} from 'src/utils/rpcError';
import { notify, type TfNotifyProblemOpts } from 'src/utils/tfNotify';

export {
  formatProblemDetailsSummary,
  isIdempotencyConflict,
  isPermissionError,
  isRetryableRpcError,
  isValidationError,
  normalizeRpcError,
  type ProblemDetails,
  type RpcErrorCode,
};

type ApiResultLike = {
  success: boolean;
  error?: string;
  code?: string;
  message?: string;
  detail?: string;
  title?: string;
  details?: Record<string, unknown>;
};

const DEFAULT_ERROR_MESSAGE = DEFAULT_RPC_ERROR_MESSAGE;

export const showSuccessNotification = (message: string) => {
  notify.success(message);
};

export const showErrorNotification = (message: string) => {
  notify.error(message);
};

export const showWarningNotification = (message: string) => {
  notify.warn(message);
};

export const showProblemNotification = (
  error: unknown,
  opts: TfNotifyProblemOpts = {},
): ProblemDetails => notify.problem(error, opts);

export const showWarningDialog = (message: string, title = 'Warning') => {
  Dialog.create({
    title,
    message,
    ok: {
      label: 'Close',
      flat: true,
      color: 'primary',
    },
    persistent: false,
  });
};

export const requestConfirmation = (
  message: string,
  title = 'Please confirm',
  confirmLabel = 'Confirm',
) =>
  new Promise<boolean>((resolve) => {
    Dialog.create({
      title,
      message,
      cancel: {
        label: 'Cancel',
        flat: true,
        color: 'grey-7',
        noCaps: true,
      },
      ok: {
        label: confirmLabel,
        outline: true,
        color: 'primary',
        noCaps: true,
      },
      persistent: true,
    })
      .onOk(() => resolve(true))
      .onCancel(() => resolve(false))
      .onDismiss(() => resolve(false));
  });

export type UnsavedChangesChoice = 'discard' | 'stay';

export type UnsavedLeaveChoice = 'save' | 'discard' | 'stay';

export const requestUnsavedChangesConfirmation = (
  message = 'Your changes are not saved. If you leave now, you will lose them.',
  title = 'Not saved',
): Promise<UnsavedChangesChoice> =>
  new Promise((resolve) => {
    Dialog.create({
      title,
      message,
      persistent: true,
      cancel: {
        label: 'Continue editing',
        flat: true,
        color: 'primary',
        noCaps: true,
      },
      ok: {
        label: 'Discard changes',
        outline: true,
        color: 'negative',
        noCaps: true,
      },
    })
      .onOk(() => resolve('discard'))
      .onCancel(() => resolve('stay'))
      .onDismiss(() => resolve('stay'));
  });

export const requestUnsavedLeaveChoice = (
  message = 'You have unsaved changes. Save before leaving, or discard them.',
  title = 'Unsaved changes',
): Promise<UnsavedLeaveChoice> =>
  new Promise((resolve) => {
    Dialog.create({
      component: () => import('src/components/ui/TfUnsavedLeaveDialog.vue'),
      componentProps: { title, message },
    })
      .onOk((choice: UnsavedLeaveChoice) => resolve(choice))
      .onCancel(() => resolve('stay'))
      .onDismiss(() => resolve('stay'));
  });

export const handleApiFailure = (
  result: unknown,
  fallbackMessage = DEFAULT_ERROR_MESSAGE,
  title = 'Request failed',
) => {
  if (result && typeof result === 'object' && 'success' in result) {
    const apiResult = result as ApiResultLike;
    if (apiResult.success) return;
    const problem = normalizeRpcError(apiResult, fallbackMessage);
    showWarningDialog(problem.message, title);
    return;
  }

  const problem = normalizeRpcError(result, fallbackMessage);
  showWarningDialog(problem.message, title);
};

/**
 * Parses raw Supabase/PostgreSQL errors, RFC 9457 Problem Details, and
 * `raise_rpc_problem` exceptions into user-friendly messages.
 * Falls back to the provided fallbackMessage if the error is unknown.
 */
export const parseSupabaseError = (
  error: unknown,
  fallbackMessage = DEFAULT_ERROR_MESSAGE,
): string => {
  if (!error) return fallbackMessage;

  const problem = normalizeRpcError(error, fallbackMessage);
  if (problem.code === 'INTERNAL_ERROR' && problem.message === fallbackMessage) {
    console.error('Supabase API Error:', error);
  }
  return problem.message;
};

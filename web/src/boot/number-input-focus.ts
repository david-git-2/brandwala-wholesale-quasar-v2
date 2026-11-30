import { defineBoot } from '#q-app';

const NUMERIC_INPUT_MODES = new Set(['numeric', 'decimal']);
const INIT_FLAG = '__tfNumberInputFocusInitialized__';

function isTargetNumericInput(el: EventTarget | null): el is HTMLInputElement {
  if (!(el instanceof HTMLInputElement)) return false;
  if (el.disabled || el.readOnly) return false;
  if (el.hasAttribute('data-keep-zero')) return false;
  return el.type === 'number' || NUMERIC_INPUT_MODES.has(el.inputMode);
}

function moveCursorToEnd(input: HTMLInputElement): void {
  const len = input.value.length;
  if (len === 0) return;

  if (input.type === 'number') {
    // <input type="number"> throws InvalidStateError on setSelectionRange; briefly switch to text
    try {
      input.type = 'text';
      input.setSelectionRange(len, len);
    } finally {
      input.type = 'number';
    }
    return;
  }

  try {
    input.setSelectionRange(len, len);
  } catch {
    // Ignore input types that do not support selection range
  }
}

function clearZeroValue(input: HTMLInputElement): boolean {
  const raw = input.value.trim();
  if (raw === '' || Number(raw) !== 0) return false;

  input.value = '';
  input.dispatchEvent(new Event('input', { bubbles: true }));
  return true;
}

export function installNumberInputFocusBehavior(): void {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  const win = window as unknown as Record<string, unknown>;
  if (win[INIT_FLAG]) return;
  win[INIT_FLAG] = true;

  let pendingMouseFocus: HTMLInputElement | null = null;

  document.addEventListener(
    'mousedown',
    (event) => {
      if (isTargetNumericInput(event.target) && document.activeElement !== event.target) {
        pendingMouseFocus = event.target;
      } else {
        pendingMouseFocus = null;
      }
    },
    true,
  );

  document.addEventListener(
    'focusin',
    (event) => {
      const target = event.target;
      if (!isTargetNumericInput(target)) return;

      const cleared = clearZeroValue(target);
      if (cleared) return;

      if (pendingMouseFocus !== target) {
        requestAnimationFrame(() => {
          if (document.activeElement === target) {
            moveCursorToEnd(target);
          }
        });
      }
    },
    true,
  );

  document.addEventListener(
    'mouseup',
    (event) => {
      const target = event.target;
      if (!pendingMouseFocus || target !== pendingMouseFocus) {
        pendingMouseFocus = null;
        return;
      }

      const input = pendingMouseFocus;
      pendingMouseFocus = null;

      requestAnimationFrame(() => {
        if (document.activeElement === input) {
          moveCursorToEnd(input);
        }
      });
    },
    true,
  );
}

export default defineBoot(() => {
  installNumberInputFocusBehavior();
});

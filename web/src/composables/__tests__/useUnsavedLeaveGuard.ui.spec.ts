import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  requestUnsavedLeaveChoice: vi.fn(),
  showErrorNotification: vi.fn(),
  routeLeaveGuards: [] as Array<() => Promise<boolean> | boolean>,
}));

vi.mock('vue-router', () => ({
  onBeforeRouteLeave: (guard: () => Promise<boolean> | boolean) => {
    mocks.routeLeaveGuards.push(guard);
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  requestUnsavedLeaveChoice: mocks.requestUnsavedLeaveChoice,
  showErrorNotification: mocks.showErrorNotification,
}));

import { useUnsavedLeaveGuard, type UnsavedLeaveGuardOptions } from '../useUnsavedLeaveGuard';

function mountGuard(options: UnsavedLeaveGuardOptions) {
  let result!: ReturnType<typeof useUnsavedLeaveGuard>;
  const Host = defineComponent({
    setup() {
      result = useUnsavedLeaveGuard(options);
      return () => null;
    },
  });
  const wrapper = mount(Host);
  return { wrapper, ...result };
}

describe('useUnsavedLeaveGuard', () => {
  beforeEach(() => {
    mocks.routeLeaveGuards.length = 0;
    vi.clearAllMocks();
  });

  it('allows leaving immediately without prompting when not dirty or when skip is true', async () => {
    const isDirty = ref(false);
    const skip = ref(false);
    const onSave = vi.fn().mockResolvedValue(true);

    const { wrapper, confirmLeave } = mountGuard({ isDirty, skip, onSave });

    expect(await confirmLeave()).toBe(true);
    expect(mocks.requestUnsavedLeaveChoice).not.toHaveBeenCalled();

    isDirty.value = true;
    skip.value = true;
    expect(await confirmLeave()).toBe(true);
    expect(mocks.requestUnsavedLeaveChoice).not.toHaveBeenCalled();

    wrapper.unmount();
  });

  it('blocks leaving when user chooses stay', async () => {
    const isDirty = ref(true);
    const onSave = vi.fn();
    const onDiscard = vi.fn();
    mocks.requestUnsavedLeaveChoice.mockResolvedValue('stay');

    const { wrapper, confirmLeave } = mountGuard({
      isDirty,
      onSave,
      onDiscard,
      title: 'Leave page?',
      message: 'Custom message',
    });

    expect(await confirmLeave()).toBe(false);
    expect(mocks.requestUnsavedLeaveChoice).toHaveBeenCalledWith('Custom message', 'Leave page?');
    expect(onSave).not.toHaveBeenCalled();
    expect(onDiscard).not.toHaveBeenCalled();

    wrapper.unmount();
  });

  it('calls onDiscard and allows leaving when user chooses discard', async () => {
    const isDirty = ref(true);
    const onSave = vi.fn();
    const onDiscard = vi.fn();
    mocks.requestUnsavedLeaveChoice.mockResolvedValue('discard');

    const { wrapper, confirmLeave } = mountGuard({ isDirty, onSave, onDiscard });

    expect(await confirmLeave()).toBe(true);
    expect(onDiscard).toHaveBeenCalledTimes(1);
    expect(onSave).not.toHaveBeenCalled();

    wrapper.unmount();
  });

  it('runs onSave when user chooses save and allows leaving only if saved and no longer dirty', async () => {
    const isDirty = ref(true);
    const onSave = vi.fn().mockImplementation(async () => {
      isDirty.value = false;
      return true;
    });
    mocks.requestUnsavedLeaveChoice.mockResolvedValue('save');

    const { wrapper, confirmLeave } = mountGuard({ isDirty, onSave });

    expect(await confirmLeave()).toBe(true);
    expect(onSave).toHaveBeenCalledTimes(1);

    // If onSave returns true but isDirty stays true, block navigation
    isDirty.value = true;
    onSave.mockResolvedValueOnce(true);
    expect(await confirmLeave()).toBe(false);

    // If onSave returns false, block navigation
    onSave.mockResolvedValueOnce(false);
    expect(await confirmLeave()).toBe(false);

    wrapper.unmount();
  });

  it('notifies error and blocks leaving when onSave throws', async () => {
    const isDirty = ref(true);
    const onSave = vi.fn().mockRejectedValueOnce(new Error('Network timeout'));
    mocks.requestUnsavedLeaveChoice.mockResolvedValue('save');

    const { wrapper, confirmLeave } = mountGuard({ isDirty, onSave });

    expect(await confirmLeave()).toBe(false);
    expect(mocks.showErrorNotification).toHaveBeenCalledWith('Network timeout');

    // Non-Error rejection falls back to generic message
    onSave.mockRejectedValueOnce('unknown');
    expect(await confirmLeave()).toBe(false);
    expect(mocks.showErrorNotification).toHaveBeenCalledWith('Failed to save changes');

    wrapper.unmount();
  });

  it('registers onBeforeRouteLeave guard delegating to confirmLeave', async () => {
    const isDirty = ref(true);
    mocks.requestUnsavedLeaveChoice.mockResolvedValue('stay');

    const { wrapper } = mountGuard({ isDirty, onSave: vi.fn().mockResolvedValue(true) });
    expect(mocks.routeLeaveGuards).toHaveLength(1);
    expect(await mocks.routeLeaveGuards[0]?.()).toBe(false);

    wrapper.unmount();
  });

  it('handles beforeunload when dirty, ignores when clean/skipped/disabled, and removes listener on unmount', () => {
    const isDirty = ref(true);
    const skip = ref(false);
    const { wrapper } = mountGuard({ isDirty, skip, onSave: vi.fn().mockResolvedValue(true) });

    const dirtyEvent = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(dirtyEvent);
    expect(dirtyEvent.defaultPrevented).toBe(true);

    skip.value = true;
    const skippedEvent = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(skippedEvent);
    expect(skippedEvent.defaultPrevented).toBe(false);

    skip.value = false;
    isDirty.value = false;
    const cleanEvent = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(cleanEvent);
    expect(cleanEvent.defaultPrevented).toBe(false);

    // Unmount cleans up listener
    isDirty.value = true;
    wrapper.unmount();
    const afterUnmount = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(afterUnmount);
    expect(afterUnmount.defaultPrevented).toBe(false);

    // beforeUnload: false never prevents unload
    const { wrapper: disabledWrapper } = mountGuard({
      isDirty: ref(true),
      onSave: vi.fn().mockResolvedValue(true),
      beforeUnload: false,
    });
    const disabledEvent = new Event('beforeunload', { cancelable: true });
    window.dispatchEvent(disabledEvent);
    expect(disabledEvent.defaultPrevented).toBe(false);
    disabledWrapper.unmount();
  });
});

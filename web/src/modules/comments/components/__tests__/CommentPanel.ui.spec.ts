// @vitest-environment jsdom
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { computed, ref } from 'vue';

const {
  authState,
  canWriteAppCommentsRef,
  commentsRef,
  isPendingRef,
  isErrorRef,
  addMutateAsyncMock,
  addIsPendingRef,
  deleteMutateAsyncMock,
  deleteIsPendingRef,
} = vi.hoisted(() => ({
  authState: {
    user: { email: 'ops@acme.com' } as { email?: string } | null,
  },
  canWriteAppCommentsRef: { value: true },
  commentsRef: { value: [] as any[] },
  isPendingRef: { value: false },
  isErrorRef: { value: false },
  addMutateAsyncMock: vi.fn(),
  addIsPendingRef: { value: false },
  deleteMutateAsyncMock: vi.fn(),
  deleteIsPendingRef: { value: false },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('../../composables/useCanWriteAppTenantComments', () => ({
  useCanWriteAppTenantComments: () => computed(() => canWriteAppCommentsRef.value),
}));

vi.mock('../../composables/useCommentsQuery', () => ({
  useCommentsQuery: () => ({
    data: ref(commentsRef.value),
    isPending: ref(isPendingRef.value),
    isError: ref(isErrorRef.value),
  }),
}));

vi.mock('../../composables/useCommentMutations', () => ({
  useCommentMutations: () => ({
    addComment: {
      mutateAsync: addMutateAsyncMock,
      isPending: ref(addIsPendingRef.value),
    },
    deleteComment: {
      mutateAsync: deleteMutateAsyncMock,
      isPending: ref(deleteIsPendingRef.value),
    },
  }),
}));

import CommentPanel from '../CommentPanel.vue';

const mountPanel = (props: Partial<{ readonly: boolean; emptyLabel: string }> = {}) =>
  mount(CommentPanel, {
    props: {
      entityType: 'shop_order',
      entityId: '100',
      ...props,
    },
    global: {
      plugins: [Quasar],
    },
  });

describe('CommentPanel', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    authState.user = { email: 'ops@acme.com' };
    commentsRef.value = [];
    isPendingRef.value = false;
    isErrorRef.value = false;
    addIsPendingRef.value = false;
    deleteIsPendingRef.value = false;
    canWriteAppCommentsRef.value = true;
    addMutateAsyncMock.mockResolvedValue(undefined);
    deleteMutateAsyncMock.mockResolvedValue(undefined);
  });

  it('hides composer and delete actions when app member cannot write comments', () => {
    canWriteAppCommentsRef.value = false;
    commentsRef.value = [
      { id: 1, body: 'Mine', created_by: 'ops@acme.com', created_at: '2026-12-01T10:00:00Z' },
    ];
    const wrapper = mountPanel();

    expect(wrapper.find('textarea').exists()).toBe(false);
    expect(wrapper.findAll('button[aria-label="Delete comment"]')).toHaveLength(0);
  });

  it('renders empty label, trims and posts new comment, and clears draft', async () => {
    const wrapper = mountPanel({ emptyLabel: 'Be the first to comment.' });
    expect(wrapper.text()).toContain('Be the first to comment.');

    const textarea = wrapper.find('textarea');
    await textarea.setValue('  Checked stock  ');
    await wrapper.findAll('button').find((b) => b.text().includes('Post'))!.trigger('click');
    await flushPromises();

    expect(addMutateAsyncMock).toHaveBeenCalledWith('Checked stock');
    expect((textarea.element as HTMLTextAreaElement).value).toBe('');
  });

  it('does not allow posting whitespace-only comment', async () => {
    const wrapper = mountPanel();
    await wrapper.find('textarea').setValue('    ');
    const postBtn = wrapper.findAll('button').find((b) => b.text().includes('Post'))!;

    expect(postBtn.attributes('disabled')).toBeDefined();
    await postBtn.trigger('click');
    expect(addMutateAsyncMock).not.toHaveBeenCalled();
  });

  it('shows delete button only for comments authored by current user (case-insensitive)', () => {
    commentsRef.value = [
      { id: 1, body: 'Mine', created_by: 'OPS@ACME.COM', created_at: '2026-12-01T10:00:00Z' },
      { id: 2, body: 'Other', created_by: 'other@acme.com', created_at: '2026-12-01T10:05:00Z' },
    ];
    const wrapper = mountPanel();
    const deleteBtns = wrapper.findAll('button[aria-label="Delete comment"]');
    expect(deleteBtns).toHaveLength(1);
  });

  it('does not treat empty created_by as authored by unauthenticated user', () => {
    authState.user = null;
    commentsRef.value = [
      { id: 3, body: 'Anon', created_by: '', created_at: '2026-12-01T10:00:00Z' },
    ];
    const wrapper = mountPanel();
    const deleteBtns = wrapper.findAll('button[aria-label="Delete comment"]');

    // BUG-HUNT: isAuthor('') compares '' === '' when authStore.user?.email is missing, showing delete button to unauthenticated user
    expect(deleteBtns).toHaveLength(0);
  });

  it('handles addComment rejection gracefully without throwing unhandled rejection', async () => {
    addMutateAsyncMock.mockRejectedValueOnce(new Error('Server error'));
    const wrapper = mountPanel();
    await wrapper.find('textarea').setValue('Will fail');

    // BUG-HUNT: submit() awaits addComment.mutateAsync(body) without try/catch
    await expect(
      (wrapper.vm as unknown as { submit: () => Promise<void> }).submit(),
    ).resolves.not.toThrow();
  });
});

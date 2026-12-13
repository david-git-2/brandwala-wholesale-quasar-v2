// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { COMMENT_ENTITY_TYPE } from '../../types/commentEntityTypes';
import CommentPanel from '../CommentPanel.vue';
import CostingFileCommentsSection from '../CostingFileCommentsSection.vue';

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({ user: { email: 'staff@acme.com' } }),
}));

vi.mock('../../composables/useCommentsQuery', () => ({
  useCommentsQuery: () => ({
    data: { value: [] },
    isPending: { value: false },
    isError: { value: false },
  }),
}));

vi.mock('../../composables/useCommentMutations', () => ({
  useCommentMutations: () => ({
    addComment: { isPending: { value: false }, mutateAsync: vi.fn() },
    deleteComment: { mutate: vi.fn() },
  }),
}));

describe('CostingFileCommentsSection', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
  });

  it('binds preorder costing file id to CommentPanel', () => {
    const wrapper = mount(CostingFileCommentsSection, {
      props: { costingFileId: 42 },
      global: { plugins: [Quasar] },
    });

    const panel = wrapper.findComponent(CommentPanel);
    expect(panel.exists()).toBe(true);
    expect(panel.props('entityType')).toBe(COMMENT_ENTITY_TYPE.costingFile);
    expect(panel.props('entityId')).toBe('42');
  });
});
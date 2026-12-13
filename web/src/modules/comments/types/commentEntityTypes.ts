/** Polymorphic entity_type values stored by add_comment / list_comments */
export const COMMENT_ENTITY_TYPE = {
  task: 'task',
  shopOrder: 'shop_order',
  costingFile: 'costing_file',
} as const;

export type CommentEntityType =
  (typeof COMMENT_ENTITY_TYPE)[keyof typeof COMMENT_ENTITY_TYPE];
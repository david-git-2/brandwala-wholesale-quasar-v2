export type PpPeopleGroupType = 'customer' | 'supplier' | 'cargo';
export type PpPeopleMemberRole = 'admin' | 'staff';

export interface PpPeopleGroup {
  id: number;
  tenant_id: number;
  name: string;
  type: PpPeopleGroupType;
  profile_id?: number | null;
  profit_rate?: number;
  member_count: number;
  created_at: string;
}

export interface PpPeopleGroupMember {
  id: number;
  people_group_id: number;
  name: string;
  email: string;
  role: PpPeopleMemberRole;
  is_active: boolean;
  created_at: string;
}
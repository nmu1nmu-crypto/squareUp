-- Fixes from Supabase's security and performance advisors.

-- ---------------------------------------------------------------- security
-- Trigger functions are never called directly; don't expose them as RPCs.
revoke all on function
  public.handle_new_user(),
  public.handle_new_group(),
  public.log_expense_activity(),
  public.log_payment_activity(),
  public.log_member_activity(),
  public.touch_updated_at(),
  public.check_line_member(),
  public.check_expense_balanced(),
  public.freeze_expense_ledger(),
  public.bump_expense_version()
from public, anon, authenticated;

-- ---------------------------------------------------------------- performance
-- Evaluate auth.uid() once per query instead of once per row.
alter policy "see yourself and people you share a group with" on public.profiles
  using (id = (select auth.uid()) or public.shares_group_with(id));
alter policy "edit your own profile" on public.profiles
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
alter policy "members see their groups" on public.groups
  using (public.is_group_member(id) or created_by = (select auth.uid()));
alter policy "anyone signed in can create a group" on public.groups
  with check (created_by = (select auth.uid()));
alter policy "members add expenses" on public.expenses
  with check (public.is_group_member(group_id) and created_by = (select auth.uid()));
alter policy "members record payments" on public.payments
  with check (public.is_group_member(group_id) and created_by = (select auth.uid()));
alter policy "members add receipts" on public.receipts
  with check (
    created_by = (select auth.uid())
    and exists (select 1 from public.expenses e
                where e.id = expense_id and public.is_group_member(e.group_id)
                  and storage_path like e.group_id::text || '/%'));
alter policy "members create invites" on public.invitations
  with check (public.is_group_member(group_id) and created_by = (select auth.uid()));
alter policy "see your own archived groups" on public.group_archives
  using (user_id = (select auth.uid()));
alter policy "archive groups you are in" on public.group_archives
  with check (user_id = (select auth.uid()) and public.is_group_member(group_id));
alter policy "unarchive your own groups" on public.group_archives
  using (user_id = (select auth.uid()));
alter policy "see who you blocked" on public.user_blocks
  using (blocker_id = (select auth.uid()));
alter policy "block people you share a group with" on public.user_blocks
  with check (blocker_id = (select auth.uid()) and public.shares_group_with(blocked_id));
alter policy "unblock" on public.user_blocks
  using (blocker_id = (select auth.uid()));
alter policy "see your own devices" on public.push_devices
  using (user_id = (select auth.uid()));
alter policy "remove your own devices" on public.push_devices
  using (user_id = (select auth.uid()));
alter policy "see your own read markers" on public.activity_reads
  using (user_id = (select auth.uid()));

-- Indexes behind foreign keys that are joined on or cascade on delete.
create index activity_expense_idx on public.activity (expense_id) where expense_id is not null;
create index activity_payment_idx on public.activity (payment_id) where payment_id is not null;
create index activity_reads_group_idx on public.activity_reads (group_id);
create index group_archives_group_idx on public.group_archives (group_id);
create index invitations_member_idx on public.invitations (group_id, member_id) where member_id is not null;
create index payments_from_idx on public.payments (group_id, from_member_id);
create index payments_to_idx on public.payments (group_id, to_member_id);
create index receipts_expense_idx on public.receipts (expense_id);
create index user_blocks_blocked_idx on public.user_blocks (blocked_id);
create index expenses_category_idx on public.expenses (category_id);

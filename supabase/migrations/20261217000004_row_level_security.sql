-- Row level security: you only ever see groups you are an active member of,
-- and everything inside them.

alter table public.profiles        enable row level security;
alter table public.groups          enable row level security;
alter table public.group_members   enable row level security;
alter table public.categories      enable row level security;
alter table public.expenses        enable row level security;
alter table public.expense_payers  enable row level security;
alter table public.expense_splits  enable row level security;
alter table public.payments        enable row level security;
alter table public.receipts        enable row level security;
alter table public.invitations     enable row level security;
alter table public.activity        enable row level security;

-- Anonymous visitors get nothing from tables. (Invite previews go through the
-- preview_invitation function, which only returns safe fields.)
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon, public;
grant execute on function public.preview_invitation(text) to anon, authenticated;
grant execute on function
  public.save_expense(jsonb),
  public.accept_invitation(text, uuid),
  public.leave_group(uuid),
  public.is_group_member(uuid),
  public.is_group_owner(uuid),
  public.shares_group_with(uuid)
to authenticated;

-- ---------------------------------------------------------------- profiles
create policy "see yourself and people you share a group with"
  on public.profiles for select to authenticated
  using (id = auth.uid() or public.shares_group_with(id));

create policy "edit your own profile"
  on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
-- Profiles are created by the auth trigger and removed with the auth user.

-- ---------------------------------------------------------------- groups
create policy "members see their groups"
  on public.groups for select to authenticated
  using (public.is_group_member(id) or created_by = auth.uid());
-- created_by = auth.uid() lets "insert ... returning" read back the new row
-- before the membership trigger's row is visible.

create policy "anyone signed in can create a group"
  on public.groups for insert to authenticated
  with check (created_by = auth.uid());

create policy "members edit group details"
  on public.groups for update to authenticated
  using (public.is_group_member(id)) with check (public.is_group_member(id));

create policy "owners delete groups"
  on public.groups for delete to authenticated
  using (public.is_group_owner(id));

-- ---------------------------------------------------------------- members
create policy "members see the member list"
  on public.group_members for select to authenticated
  using (public.is_group_member(group_id));

-- Members can add placeholders (friends not on the app). Real users join only
-- through accept_invitation.
create policy "members add placeholders"
  on public.group_members for insert to authenticated
  with check (
    public.is_group_member(group_id)
    and user_id is null
    and role = 'member'
  );

create policy "members edit member names"
  on public.group_members for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

-- Only placeholders with no history can be hard-deleted (the FKs from
-- payers/splits/payments block it otherwise).
create policy "members remove unused placeholders"
  on public.group_members for delete to authenticated
  using (public.is_group_member(group_id) and user_id is null);

-- Column-level: nobody can change who a member *is* or their role directly.
revoke update on public.group_members from authenticated;
grant update (display_name, email) on public.group_members to authenticated;

-- ---------------------------------------------------------------- categories
create policy "categories are public to signed-in users"
  on public.categories for select to authenticated using (true);
revoke insert, update, delete on public.categories from authenticated;

-- ---------------------------------------------------------------- expenses
create policy "members see expenses"
  on public.expenses for select to authenticated
  using (public.is_group_member(group_id));
create policy "members add expenses"
  on public.expenses for insert to authenticated
  with check (public.is_group_member(group_id) and created_by = auth.uid());
create policy "members edit expenses"
  on public.expenses for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));
-- No hard delete from the app: set deleted_at instead (keeps the feed and undo).
revoke delete on public.expenses from authenticated;

create policy "members see payers"
  on public.expense_payers for all to authenticated
  using (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)))
  with check (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)));

create policy "members see splits"
  on public.expense_splits for all to authenticated
  using (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)))
  with check (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)));

-- ---------------------------------------------------------------- payments
create policy "members see payments"
  on public.payments for select to authenticated
  using (public.is_group_member(group_id));
create policy "members record payments"
  on public.payments for insert to authenticated
  with check (public.is_group_member(group_id) and created_by = auth.uid());
create policy "members edit payments"
  on public.payments for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));
revoke delete on public.payments from authenticated;

-- ---------------------------------------------------------------- receipts
create policy "members see receipts"
  on public.receipts for select to authenticated
  using (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)));
create policy "members add receipts"
  on public.receipts for insert to authenticated
  with check (
    created_by = auth.uid()
    and exists (select 1 from public.expenses e
                where e.id = expense_id and public.is_group_member(e.group_id)
                  and storage_path like e.group_id::text || '/%'));
create policy "members remove receipts"
  on public.receipts for delete to authenticated
  using (exists (select 1 from public.expenses e
                 where e.id = expense_id and public.is_group_member(e.group_id)));

-- ---------------------------------------------------------------- invitations
create policy "members see invites"
  on public.invitations for select to authenticated
  using (public.is_group_member(group_id));
create policy "members create invites"
  on public.invitations for insert to authenticated
  with check (public.is_group_member(group_id) and created_by = auth.uid());
create policy "members revoke invites"
  on public.invitations for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));

-- ---------------------------------------------------------------- activity
create policy "members see activity"
  on public.activity for select to authenticated
  using (public.is_group_member(group_id));
-- Written only by triggers.
revoke insert, update, delete on public.activity from authenticated;

-- Pinned groups follow the account, so every device shows the same ones.
--
-- One row per person holding the whole list, top first, so a new order is
-- saved in one go. No row means they have never pinned anything. Ids of
-- groups since left or deleted do no harm: the app only orders the groups
-- it can already see.
create table public.pinned_groups (
  user_id uuid primary key default auth.uid()
    references public.profiles (id) on delete cascade,
  group_ids uuid[] not null default '{}'
    check (cardinality(group_ids) <= 500 and array_position(group_ids, null) is null)
);

alter table public.pinned_groups enable row level security;

create policy "see your own pins"
  on public.pinned_groups for select to authenticated
  using (user_id = (select auth.uid()));

create policy "save your own pins"
  on public.pinned_groups for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy "change your own pins"
  on public.pinned_groups for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

revoke all on public.pinned_groups from anon, authenticated;
grant select, insert, update on public.pinned_groups to authenticated;

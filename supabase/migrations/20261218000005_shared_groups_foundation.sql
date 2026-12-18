-- Foundation for real multi-user groups: push devices, unread markers,
-- notification settings, safe concurrent edits, email invites and
-- cross-currency settle-ups. See the shared-groups plan.

-- ---------------------------------------------------------------- notification settings
alter table public.profiles
  add column notify_expenses boolean not null default true,
  add column notify_payments boolean not null default true,
  add column notify_members  boolean not null default true;

-- ---------------------------------------------------------------- push devices
-- One row per phone that can receive push notifications. A person can have
-- several phones; a phone belongs to whoever signed in on it last.
create table public.push_devices (
  token text primary key check (char_length(token) between 10 and 4096),
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  platform text not null check (platform in ('ios', 'android')),
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index push_devices_user_idx on public.push_devices (user_id);

alter table public.push_devices enable row level security;

create policy "see your own devices"
  on public.push_devices for select to authenticated
  using (user_id = auth.uid());
create policy "remove your own devices"
  on public.push_devices for delete to authenticated
  using (user_id = auth.uid());
-- Adding and refreshing goes through register_push_device, because a token
-- that moves to a new account must be taken from the old one.
revoke insert, update on public.push_devices from authenticated;
revoke all on public.push_devices from anon;

create or replace function public.register_push_device(p_token text, p_platform text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '28000';
  end if;
  insert into public.push_devices (token, user_id, platform)
  values (p_token, auth.uid(), p_platform)
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        last_seen_at = now();
end;
$$;

revoke all on function public.register_push_device(text, text) from public, anon;
grant execute on function public.register_push_device(text, text) to authenticated;

-- ---------------------------------------------------------------- unread markers
-- When each person last looked at each group, for unread badges.
create table public.activity_reads (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  group_id uuid not null references public.groups (id) on delete cascade,
  last_read_at timestamptz not null default now(),
  primary key (user_id, group_id)
);

alter table public.activity_reads enable row level security;

create policy "see your own read markers"
  on public.activity_reads for select to authenticated
  using (user_id = auth.uid());
revoke insert, update, delete on public.activity_reads from authenticated;
revoke all on public.activity_reads from anon;

create or replace function public.mark_group_read(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_group_member(p_group) then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;
  insert into public.activity_reads (user_id, group_id, last_read_at)
  values (auth.uid(), p_group, now())
  on conflict (user_id, group_id) do update set last_read_at = now();
end;
$$;

revoke all on function public.mark_group_read(uuid) from public, anon;
grant execute on function public.mark_group_read(uuid) to authenticated;

-- Unread activity per group for the signed-in person, not counting their own.
create or replace view public.group_unread
with (security_invoker = true)
as
select a.group_id, count(*)::int as unread
from public.activity a
left join public.activity_reads r
  on r.group_id = a.group_id and r.user_id = auth.uid()
where a.created_at > coalesce(r.last_read_at, '-infinity')
  and a.actor_id is distinct from auth.uid()
group by a.group_id;

revoke all on public.group_unread from anon;
grant select on public.group_unread to authenticated;

-- ---------------------------------------------------------------- safe concurrent edits
-- Every edit bumps version. save_expense refuses an edit made from an old
-- copy, so two people editing at once can't silently overwrite each other.
alter table public.expenses
  add column version int not null default 1;

create or replace function public.bump_expense_version()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.version := old.version + 1;
  return new;
end;
$$;

create trigger expenses_bump_version before update on public.expenses
  for each row execute function public.bump_expense_version();

-- Same as before, plus: when editing, "version" in the payload must match.
create or replace function public.save_expense(payload jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  eid uuid := (payload ->> 'id')::uuid;
  expected int := (payload ->> 'version')::int;
begin
  if eid is null then
    insert into public.expenses (
      group_id, description, notes, category_id, currency, amount_minor,
      split_method, expense_date)
    values (
      (payload ->> 'group_id')::uuid,
      payload ->> 'description',
      payload ->> 'notes',
      coalesce(payload ->> 'category_id', 'general'),
      upper(payload ->> 'currency'),
      (payload ->> 'amount_minor')::bigint,
      coalesce(payload ->> 'split_method', 'equal')::public.split_method,
      coalesce((payload ->> 'expense_date')::date, current_date))
    returning id into eid;
  else
    if expected is not null and expected <> (
      select version from public.expenses where id = eid and deleted_at is null) then
      raise exception 'Someone else just changed this expense. Reload to see the latest.'
        using errcode = '40001';
    end if;
    update public.expenses set
      description  = payload ->> 'description',
      notes        = payload ->> 'notes',
      category_id  = coalesce(payload ->> 'category_id', category_id),
      amount_minor = (payload ->> 'amount_minor')::bigint,
      split_method = coalesce(payload ->> 'split_method', split_method::text)::public.split_method,
      expense_date = coalesce((payload ->> 'expense_date')::date, expense_date)
    where id = eid and deleted_at is null;
    if not found then
      raise exception 'Expense not found' using errcode = 'P0002';
    end if;
    delete from public.expense_payers where expense_id = eid;
    delete from public.expense_splits where expense_id = eid;
  end if;

  insert into public.expense_payers (expense_id, member_id, amount_minor)
  select eid, (p ->> 'member_id')::uuid, (p ->> 'amount_minor')::bigint
  from jsonb_array_elements(payload -> 'payers') p;

  insert into public.expense_splits (expense_id, member_id, owed_minor, percent_bp, shares)
  select eid, (s ->> 'member_id')::uuid, (s ->> 'owed_minor')::bigint,
         (s ->> 'percent_bp')::int, (s ->> 'shares')::int
  from jsonb_array_elements(payload -> 'splits') s;

  set constraints public.expenses_balanced, public.expense_payers_balanced,
    public.expense_splits_balanced immediate;
  return eid;
end;
$$;

-- ---------------------------------------------------------------- email invites
-- An invite can name the email it was sent to. When that person signs up
-- with the same email, the app shows the invite even without the link.
alter table public.invitations
  add column invited_email text
    check (invited_email is null or invited_email ~ '^[^@\s]+@[^@\s]+$');
-- Emailed invites sit beside the group's one shareable link, so that rule
-- now only covers invites with no email.
drop index public.invitations_one_open_link_per_group;
create unique index invitations_one_open_link_per_group
  on public.invitations (group_id)
  where member_id is null and invited_email is null and revoked_at is null;
create index invitations_email_idx on public.invitations (lower(invited_email))
  where invited_email is not null and revoked_at is null;

-- The group link function now leaves emailed invites alone.
create or replace function public.group_invite_link(p_group uuid, p_new boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  t text;
begin
  if not public.is_group_member(p_group) then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;
  if p_new then
    update public.invitations set revoked_at = now()
    where group_id = p_group and member_id is null and invited_email is null and revoked_at is null;
  end if;
  select token into t from public.invitations
  where group_id = p_group and member_id is null and invited_email is null and revoked_at is null
    and expires_at > now();
  if t is null then
    -- An expired open link would block the unique index: retire it first.
    update public.invitations set revoked_at = now()
    where group_id = p_group and member_id is null and invited_email is null and revoked_at is null;
    insert into public.invitations (group_id, created_by, expires_at)
    values (p_group, auth.uid(), 'infinity')
    returning token into t;
  end if;
  return t;
end;
$$;

-- Open invites addressed to the signed-in person's email. Returns only what
-- the join card needs, never other members' details.
create or replace function public.my_pending_invitations()
returns table (token text, group_id uuid, group_name text, invited_by text)
language sql
stable
security definer
set search_path = ''
as $$
  select i.token, g.id, g.name, p.display_name
  from public.invitations i
  join public.groups g on g.id = i.group_id
  left join public.profiles p on p.id = i.created_by
  where i.invited_email is not null
    and lower(i.invited_email) = (select lower(u.email) from auth.users u where u.id = auth.uid())
    and i.revoked_at is null
    and i.expires_at > now()
    and not exists (select 1 from public.group_members m
                    where m.group_id = i.group_id and m.user_id = auth.uid()
                      and m.left_at is null);
$$;

revoke all on function public.my_pending_invitations() from public, anon;
grant execute on function public.my_pending_invitations() to authenticated;

-- ---------------------------------------------------------------- cross-currency settle-up
-- A payment is recorded in the currency that was owed, so the ledger lands
-- exactly on zero. What actually changed hands is kept for display, e.g.
-- "You paid Sam £102 (settles €120)".
alter table public.payments
  add column paid_currency public.currency_code,
  add column paid_amount_minor bigint check (paid_amount_minor is null or paid_amount_minor > 0),
  add column fx_rate numeric(20, 10) check (fx_rate is null or fx_rate > 0),
  add constraint payments_paid_all_or_none check (
    (paid_currency is null and paid_amount_minor is null and fx_rate is null)
    or (paid_currency is not null and paid_amount_minor is not null and fx_rate is not null));

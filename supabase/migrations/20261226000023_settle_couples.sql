-- Settle together: two people in a group (a couple) who settle up as one.
--
-- They still add expenses and split bills as two people. Only settling up is
-- combined: their two balances are added together, and one payment from or to
-- either of them counts for both. The link is per group and can be undone.
--
-- Payments stay between two members, so nothing about payments changes. Once
-- a couple has settled, the two can be left with opposite balances (-10 and
-- +10); that is between them, and only shows again if they are unlinked.

create table public.settle_couples (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  member_a uuid not null unique,
  member_b uuid not null unique,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check (member_a <> member_b),
  -- Both are in this group.
  foreign key (group_id, member_a)
    references public.group_members (group_id, id) on delete cascade,
  foreign key (group_id, member_b)
    references public.group_members (group_id, id) on delete cascade
);
create index settle_couples_group_idx on public.settle_couples (group_id);

alter table public.settle_couples enable row level security;
create policy "members see couples"
  on public.settle_couples for select to authenticated
  using (public.is_group_member(group_id));
-- Written only through the two functions below.
revoke all on public.settle_couples from anon, authenticated;
grant select on public.settle_couples to authenticated;

-- Links two people. Anyone in the group can, like the rest of a group's
-- people and payments. Each person can be in one couple per group.
create or replace function public.link_couple(p_group uuid, p_a uuid, p_b uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_group_member(p_group) then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;
  -- One at a time per group, so nobody ends up in two couples.
  perform 1 from public.groups where id = p_group for update;
  if p_a = p_b or (
    select count(*) from public.group_members
    where group_id = p_group and id in (p_a, p_b) and left_at is null
  ) <> 2 then
    raise exception 'Pick two people in this group' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.settle_couples c
    where c.member_a in (p_a, p_b) or c.member_b in (p_a, p_b)
  ) then
    raise exception 'One of them already settles with someone'
      using errcode = '23505';
  end if;
  insert into public.settle_couples (group_id, member_a, member_b)
  values (p_group, p_a, p_b);
end;
$$;

-- Unlinks the couple [p_member] is in. Does nothing if they aren't in one.
create or replace function public.unlink_couple(p_group uuid, p_member uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_group_member(p_group) then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;
  delete from public.settle_couples
  where group_id = p_group and p_member in (member_a, member_b);
end;
$$;

revoke all on function public.link_couple(uuid, uuid, uuid) from public, anon;
revoke all on function public.unlink_couple(uuid, uuid) from public, anon;
grant execute on function public.link_couple(uuid, uuid, uuid) to authenticated;
grant execute on function public.unlink_couple(uuid, uuid) to authenticated;

-- What each member has to settle: their own balance, or for someone in a
-- couple the two balances added together (the same total for both).
-- Internal: only the functions below call it.
create or replace function public.settle_balances(p_group uuid)
returns table (member_id uuid, currency text, balance_minor bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with units as (
    select m.id as member_id, coalesce(c.id, m.id) as unit
    from public.group_members m
    left join public.settle_couples c
      on c.group_id = m.group_id and m.id in (c.member_a, c.member_b)
    where m.group_id = p_group
  ), totals as (
    select u.unit, b.currency::text as currency,
           sum(b.balance_minor)::bigint as balance_minor
    from public.member_balances b
    join units u on u.member_id = b.member_id
    where b.group_id = p_group
    group by u.unit, b.currency
  )
  select u.member_id, t.currency, t.balance_minor
  from units u join totals t on t.unit = u.unit
$$;
revoke all on function public.settle_balances(uuid) from public, anon, authenticated;

-- Bank details: either half of a couple can pay, and either can be paid, so
-- this now goes by what they settle together.
create or replace function public.owes_user(payee uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.group_members me
    join public.group_members them
      on them.group_id = me.group_id and them.user_id = payee
     and them.left_at is null
    cross join lateral public.settle_balances(me.group_id) mb
    cross join lateral public.settle_balances(me.group_id) tb
    where me.user_id = auth.uid() and me.left_at is null
      and mb.member_id = me.id and mb.balance_minor < 0
      and tb.member_id = them.id and tb.balance_minor > 0
      and tb.currency = mb.currency
  );
$$;

-- Reminders: a couple who are square together aren't reminded, and both
-- halves of one that isn't are. Otherwise the same as before.
create or replace function public.due_settle_reminders()
returns table (group_id uuid, user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select g.id, m.user_id
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and m.user_id is not null and m.left_at is null
  join public.profiles p on p.id = m.user_id
  cross join lateral (
    select (now() at time zone coalesce(nullif(p.time_zone, ''), 'Europe/London'))
      as local_now
  ) t
  where g.end_date is not null
    and t.local_now::date between g.end_date + 1 and g.end_date + 3
    and extract(hour from t.local_now) >= 9
    and p.notify_payments
    and not exists (
      select 1 from public.settle_reminders r
      where r.group_id = g.id and r.user_id = m.user_id)
    and not exists (
      select 1 from public.group_archives ga
      where ga.group_id = g.id and ga.user_id = m.user_id)
    and exists (
      select 1 from public.settle_balances(g.id) b
      where b.member_id = m.id and b.balance_minor <> 0)
$$;

-- Adds couple_id, so send-push can settle a couple as one. Both halves of a
-- couple are always listed, even one whose own balance is zero.
drop function public.settle_reminder_group(uuid);
create function public.settle_reminder_group(p_group uuid)
returns table (
  member_id uuid,
  user_id uuid,
  name text,
  currency text,
  balance_minor bigint,
  email text,
  wants_email boolean,
  badge int,
  ios_tokens text[],
  couple_id uuid
)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.user_id,
         m.display_name,
         b.currency::text, coalesce(b.balance_minor, 0),
         u.email::text,
         coalesce(p.notify_email, false),
         case when m.user_id is null then 0
              else public.unread_notification_count(m.user_id) end,
         array(select d.token from public.push_devices d
               where d.user_id = m.user_id and d.platform = 'ios'),
         c.id
  from public.group_members m
  left join public.profiles p on p.id = m.user_id
  left join auth.users u on u.id = m.user_id
  left join public.settle_couples c
    on c.group_id = m.group_id and m.id in (c.member_a, c.member_b)
  left join public.member_balances b
    on b.group_id = m.group_id and b.member_id = m.id and b.balance_minor <> 0
  where m.group_id = p_group and (b.member_id is not null or c.id is not null)
  order by m.created_at, m.id
$$;
revoke all on function public.settle_reminder_group(uuid) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.settle_reminder_group(uuid) to service_role;
  end if;
end $$;

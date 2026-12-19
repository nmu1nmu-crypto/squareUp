-- Settle-up notices and end-of-trip reminders.
--
-- 1. record_settlement(): saves a settle-up (one payment per group, several
--    when settling across groups) in one go, with a breakdown of how the
--    amount was worked out. Everyone it touches (the person on the other
--    side, and when simplified anyone whose debts it stands in for) gets
--    that breakdown as a phone notification and an email, via send-push.
-- 2. End-of-trip reminders: the day after a group's end date, everyone who
--    still owes or is owed in it gets a push and an email to settle up.
--    Groups without dates are left to people to settle themselves.
-- 3. profiles.notify_email: lets people turn the emails off.
--
-- Nothing here can make saving a payment fail: if push or email isn't set
-- up, the notice just isn't sent.

-- ---------------------------------------------------------------- settings
alter table public.profiles
  add column if not exists notify_email boolean not null default true;

-- ---------------------------------------------------------------- settlements
create table public.settlements (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  -- The breakdown written by the app: names, amounts, how it was worked out.
  details jsonb not null check (pg_column_size(details) <= 65536),
  -- Who is told about it (never the person who recorded it).
  notify uuid[] not null default '{}' check (cardinality(notify) <= 50),
  notified_at timestamptz
);
create index settlements_created_by_idx on public.settlements (created_by);
alter table public.settlements enable row level security;

-- Whoever recorded it and whoever it was sent to can read it back.
create policy "own and notified see settlements"
  on public.settlements for select to authenticated
  using (created_by = auth.uid() or auth.uid() = any (notify));
revoke insert, update, delete on public.settlements from authenticated, anon;

alter table public.payments
  add column if not exists settlement_id uuid
    references public.settlements (id) on delete set null;
create index if not exists payments_settlement_idx
  on public.payments (settlement_id) where settlement_id is not null;

-- Saves a settle-up: every payment in [p_payments] (each
-- {group_id, from_member_id, to_member_id, currency, amount_minor}), linked
-- to one settlement row holding [p_details]. All or nothing. Same rule as
-- recording a payment yourself: only in groups I'm a member of.
-- [p_notify] may only name people who share one of those groups.
create or replace function public.record_settlement(
  p_payments jsonb,
  p_details jsonb,
  p_notify uuid[] default '{}',
  p_method text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  sid uuid;
  p jsonb;
  groups uuid[];
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Sign in first';
  end if;
  if jsonb_typeof(p_payments) <> 'array' or jsonb_array_length(p_payments) = 0
     or jsonb_array_length(p_payments) > 50 then
    raise exception 'Expected 1 to 50 payments';
  end if;

  select array_agg(distinct (x ->> 'group_id')::uuid) into groups
    from jsonb_array_elements(p_payments) x;
  if exists (select 1 from unnest(groups) gid
             where not public.is_group_member(gid)) then
    raise exception 'Not a member of that group' using errcode = '42501';
  end if;

  -- Only tell people who are in one of these groups (and not me).
  p_notify := array(
    select distinct n from unnest(coalesce(p_notify, '{}')) n
    where n is distinct from me
      and exists (
        select 1 from public.group_members m
        where m.user_id = n and m.group_id = any (groups)
          and m.left_at is null)
  );

  insert into public.settlements (created_by, details, notify)
  values (me, coalesce(p_details, '{}'), p_notify)
  returning id into sid;

  for p in select * from jsonb_array_elements(p_payments) loop
    insert into public.payments
      (group_id, from_member_id, to_member_id, currency, amount_minor,
       method, settlement_id, created_by)
    values (
      (p ->> 'group_id')::uuid,
      (p ->> 'from_member_id')::uuid,
      (p ->> 'to_member_id')::uuid,
      p ->> 'currency',
      (p ->> 'amount_minor')::bigint,
      p_method,
      sid,
      me);
  end loop;

  -- Sent after this commits (pg_net), so a failed save sends nothing.
  if cardinality(p_notify) > 0 then
    perform public.post_to_send_push(jsonb_build_object('settlement_id', sid));
  end if;
  return sid;
end;
$$;
revoke all on function public.record_settlement(jsonb, jsonb, uuid[], text) from public, anon;
grant execute on function public.record_settlement(jsonb, jsonb, uuid[], text) to authenticated;

-- Posts {kind, id} to send-push with the shared secret, like queue_push().
-- pg_net sends it after the transaction commits, so a failed save sends
-- nothing. Missing Vault secrets or pg_net: does nothing.
create or replace function public.post_to_send_push(body jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  fn_url text;
  fn_secret text;
begin
  select decrypted_secret into fn_url
    from vault.decrypted_secrets where name = 'push_function_url';
  select decrypted_secret into fn_secret
    from vault.decrypted_secrets where name = 'push_webhook_secret';
  if fn_url is null or fn_secret is null then
    return;
  end if;
  perform net.http_post(
    url := fn_url,
    body := body,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', fn_secret),
    timeout_milliseconds := 20000);
exception when others then
  raise warning 'send-push not called: %', sqlerrm;
end;
$$;
revoke all on function public.post_to_send_push(jsonb) from public, anon, authenticated;

-- Who to tell about one settlement, with their email and phones.
-- Service role only.
create or replace function public.settlement_targets(p_settlement uuid)
returns table (
  user_id uuid,
  name text,
  email text,
  wants_push boolean,
  wants_email boolean,
  badge int,
  ios_tokens text[]
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.display_name, u.email::text,
         p.notify_payments,
         p.notify_payments and p.notify_email,
         public.unread_notification_count(p.id),
         array(select d.token from public.push_devices d
               where d.user_id = p.id and d.platform = 'ios')
  from public.settlements s
  cross join lateral unnest(s.notify) n(uid)
  join public.profiles p on p.id = n.uid
  left join auth.users u on u.id = p.id
  where s.id = p_settlement
$$;
revoke all on function public.settlement_targets(uuid) from public, anon, authenticated;

-- The generic "X recorded a payment" push skips people who get the full
-- breakdown for that payment instead. Same as before otherwise.
create or replace function public.push_targets(p_activity bigint)
returns table (
  token text,
  platform text,
  user_id uuid,
  badge int,
  kind text,
  group_id uuid,
  group_name text,
  actor_name text,
  other_name text,
  summary jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select d.token, d.platform, m.user_id,
         public.unread_notification_count(m.user_id),
         a.kind, a.group_id, g.name,
         coalesce(actor.display_name, ap.display_name, 'Someone'),
         coalesce(other.display_name, a.summary ->> 'display_name'),
         a.summary
  from public.activity a
  join public.groups g on g.id = a.group_id
  join public.group_members m
    on m.group_id = a.group_id and m.user_id is not null and m.left_at is null
  join public.profiles p on p.id = m.user_id
  join public.push_devices d on d.user_id = m.user_id
  left join public.group_members actor
    on actor.group_id = a.group_id and actor.user_id = a.actor_id
  left join public.profiles ap on ap.id = a.actor_id
  left join public.group_members other
    on other.group_id = a.group_id
   and other.id = nullif(a.summary ->> 'to_member_id', '')::uuid
  where a.id = p_activity
    and a.kind = any (public.notification_kinds())
    and m.user_id is distinct from a.actor_id
    and case
          when a.kind like 'expense\_%' then p.notify_expenses
          when a.kind like 'payment\_%' then p.notify_payments
          else p.notify_members
        end
    and not (
      a.kind = 'payment_added' and exists (
        select 1 from public.payments pay
        join public.settlements s on s.id = pay.settlement_id
        where pay.id = a.payment_id and m.user_id = any (s.notify)))
$$;

-- ---------------------------------------------------------------- end-of-trip reminders
create table public.settle_reminders (
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  sent_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
alter table public.settle_reminders enable row level security;
revoke all on public.settle_reminders from anon, authenticated;

-- People due a reminder now: the group has an end date, it is the day
-- after it (or up to 3 days after, in case a run was missed) and at least
-- 9am where they live, they still owe or are owed something there, they
-- haven't archived it, and they haven't had this reminder yet.
-- Service role only.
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
      select 1 from public.member_balances b
      where b.group_id = g.id and b.member_id = m.id and b.balance_minor <> 0)
$$;
revoke all on function public.due_settle_reminders() from public, anon, authenticated;

-- Everything send-push needs to word one group's reminder: each member's
-- balance per currency, with names and (for real people) their email and
-- phones. Service role only.
create or replace function public.settle_reminder_group(p_group uuid)
returns table (
  member_id uuid,
  user_id uuid,
  name text,
  currency text,
  balance_minor bigint,
  email text,
  wants_email boolean,
  badge int,
  ios_tokens text[]
)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.user_id,
         m.display_name,
         b.currency::text, b.balance_minor,
         u.email::text,
         coalesce(p.notify_email, false),
         case when m.user_id is null then 0
              else public.unread_notification_count(m.user_id) end,
         array(select d.token from public.push_devices d
               where d.user_id = m.user_id and d.platform = 'ios')
  from public.group_members m
  left join public.profiles p on p.id = m.user_id
  left join auth.users u on u.id = m.user_id
  join public.member_balances b
    on b.group_id = m.group_id and b.member_id = m.id
  where m.group_id = p_group and b.balance_minor <> 0
$$;
revoke all on function public.settle_reminder_group(uuid) from public, anon, authenticated;

-- Called hourly by pg_cron: asks send-push to send any reminders now due.
create or replace function public.queue_settle_reminders()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.due_settle_reminders()) then
    perform public.post_to_send_push(jsonb_build_object('reminders', true));
  end if;
end;
$$;
revoke all on function public.queue_settle_reminders() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.settlement_targets(uuid) to service_role;
    grant execute on function public.due_settle_reminders() to service_role;
    grant execute on function public.settle_reminder_group(uuid) to service_role;
    grant all on public.settle_reminders to service_role;
    grant all on public.settlements to service_role;
  end if;
end $$;

-- Hourly, at 5 past. Only where pg_cron is available (it is on Supabase).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('settle-reminders', '5 * * * *',
      'select public.queue_settle_reminders()');
  end if;
end $$;

-- Notifications: system changes stay quiet, and Android phones get pushes.
--
-- 1. Changes made with no signed-in person behind them (a one-off fix run
--    on the database, like the padel category update) no longer push
--    "Someone edited ..." to everyone, and no longer count towards the
--    unread number on the app icon. The bell in the app already left them
--    out, so the icon and the bell now agree.
-- 2. push_devices_for(): every phone (iPhone and Android) of a list of
--    people, so settle-up notices and end-of-trip reminders reach Android
--    phones too. Service role only.

create or replace function public.unread_notification_count(p_user uuid)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int
  from public.activity a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = p_user and m.left_at is null
  left join public.activity_reads r
    on r.group_id = a.group_id and r.user_id = p_user
  where a.kind = any (public.notification_kinds())
    and a.actor_id is not null
    and a.actor_id is distinct from p_user
    and a.created_at > coalesce(r.last_read_at, '-infinity')
$$;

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
    and a.actor_id is not null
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

create or replace function public.queue_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  fn_url text;
  fn_secret text;
begin
  -- No one signed in made this change (a fix run on the database): quiet.
  if new.actor_id is null or not (new.kind = any (public.notification_kinds())) then
    return null;
  end if;
  begin
    select decrypted_secret into fn_url
      from vault.decrypted_secrets where name = 'push_function_url';
    select decrypted_secret into fn_secret
      from vault.decrypted_secrets where name = 'push_webhook_secret';
    if fn_url is null or fn_secret is null then
      return null;
    end if;
    perform net.http_post(
      url := fn_url,
      body := jsonb_build_object('activity_id', new.id),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-push-secret', fn_secret),
      timeout_milliseconds := 10000);
  exception when others then
    -- Never let a push problem undo someone's expense.
    raise warning 'push not queued for activity %: %', new.id, sqlerrm;
  end;
  return null;
end;
$$;
revoke all on function public.queue_push() from public, anon, authenticated;

create or replace function public.push_devices_for(p_users uuid[])
returns table (user_id uuid, token text, platform text)
language sql
stable
security definer
set search_path = ''
as $$
  select d.user_id, d.token, d.platform
  from public.push_devices d
  where d.user_id = any (p_users)
$$;
revoke all on function public.push_devices_for(uuid[]) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.push_devices_for(uuid[]) to service_role;
  end if;
end $$;

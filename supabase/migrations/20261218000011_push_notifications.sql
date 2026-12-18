-- Push notifications: when someone adds, edits or deletes an expense (or
-- records a payment, or joins), everyone else in the group gets a push on
-- their phone, if they allowed notifications and kept the switch on.
--
-- Flow: activity row inserted -> queue_push() trigger -> pg_net POST to the
-- send-push Edge Function (with a shared secret from Vault) -> the function
-- reads push_targets() and sends each phone a notification through Apple.
-- Nothing here can make saving an expense fail: if push isn't set up yet
-- (no Vault secrets, no pg_net) the trigger just does nothing.

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
end $$;

-- The kinds that show on the bell and send a push. Same list as
-- AppNotification.kinds in the app.
create or replace function public.notification_kinds()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array[
    'expense_added', 'expense_updated', 'expense_deleted', 'expense_restored',
    'payment_added', 'payment_deleted', 'member_joined', 'placeholder_claimed'
  ]
$$;

-- What the bell would show for one person: others' activity in groups they
-- are in, since they last cleared it. Becomes the number on the app icon.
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
    and a.actor_id is distinct from p_user
    and a.created_at > coalesce(r.last_read_at, '-infinity')
$$;

-- Every phone that should hear about one activity row, with what to say.
-- Only the send-push function (service role) may call it.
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
$$;

revoke all on function public.unread_notification_count(uuid) from public, anon, authenticated;
revoke all on function public.push_targets(bigint) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.unread_notification_count(uuid) to service_role;
    grant execute on function public.push_targets(bigint) to service_role;
  end if;
end $$;

-- A phone Apple says is gone (app deleted, token expired). Service role only.
create or replace function public.forget_push_device(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.push_devices where token = p_token
$$;
revoke all on function public.forget_push_device(text) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.forget_push_device(text) to service_role;
  end if;
end $$;

-- Hands each new activity row to send-push. The URL and secret live in
-- Vault (names push_function_url and push_webhook_secret), so they're not
-- in the repo. Missing either: push is off and nothing happens.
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
  if not (new.kind = any (public.notification_kinds())) then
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

create trigger activity_queue_push after insert on public.activity
  for each row execute function public.queue_push();

-- Clearing notifications from the bell list: an X on each one, and
-- "Clear all". Per person, so clearing never hides anything from others,
-- and kept on the server so it holds on every phone and the web app.
--
-- notification_dismissals: one row per notification someone cleared.
-- profiles.notifications_cleared_at: "Clear all" hides everything up to then.

create table public.notification_dismissals (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  activity_id bigint not null references public.activity (id) on delete cascade,
  dismissed_at timestamptz not null default now(),
  primary key (user_id, activity_id)
);
create index notification_dismissals_activity_idx
  on public.notification_dismissals (activity_id);

alter table public.notification_dismissals enable row level security;
create policy "see your own cleared notifications"
  on public.notification_dismissals for select to authenticated
  using (user_id = (select auth.uid()));
create policy "clear your own notifications"
  on public.notification_dismissals for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "bring back your own notifications"
  on public.notification_dismissals for delete to authenticated
  using (user_id = (select auth.uid()));
revoke update on public.notification_dismissals from authenticated;
revoke all on public.notification_dismissals from anon;

alter table public.profiles
  add column if not exists notifications_cleared_at timestamptz;

-- "Clear all": hides everything so far and clears the badge. The single
-- dismissals before now aren't needed any more.
create or replace function public.clear_notifications()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Sign in first' using errcode = '28000';
  end if;
  update public.profiles set notifications_cleared_at = now() where id = me;
  delete from public.notification_dismissals where user_id = me;
  insert into public.activity_reads (user_id, group_id, last_read_at)
  select me, m.group_id, now()
  from public.group_members m
  where m.user_id = me and m.left_at is null
  on conflict (user_id, group_id) do update set last_read_at = now();
end;
$$;
revoke all on function public.clear_notifications() from public, anon;
grant execute on function public.clear_notifications() to authenticated;

-- The app icon number leaves out what was cleared, like the bell.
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
  join public.profiles p on p.id = p_user
  left join public.activity_reads r
    on r.group_id = a.group_id and r.user_id = p_user
  where a.kind = any (public.notification_kinds())
    and a.actor_id is not null
    and a.actor_id is distinct from p_user
    and a.created_at > coalesce(r.last_read_at, '-infinity')
    and a.created_at > coalesce(p.notifications_cleared_at, '-infinity')
    and not exists (
      select 1 from public.notification_dismissals x
      where x.user_id = p_user and x.activity_id = a.id)
$$;

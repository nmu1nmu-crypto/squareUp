-- Personal group archive, more account settings, and a blocklist.

-- ---------------------------------------------------------------- archive
-- Archiving is personal: it hides a settled group from my Groups list only.
-- Everyone else still sees it as normal.
create table public.group_archives (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  group_id uuid not null references public.groups (id) on delete cascade,
  archived_at timestamptz not null default now(),
  primary key (user_id, group_id)
);

alter table public.group_archives enable row level security;

create policy "see your own archived groups"
  on public.group_archives for select to authenticated
  using (user_id = auth.uid());

create policy "archive groups you are in"
  on public.group_archives for insert to authenticated
  with check (user_id = auth.uid() and public.is_group_member(group_id));

create policy "unarchive your own groups"
  on public.group_archives for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, delete on public.group_archives to authenticated;

-- ---------------------------------------------------------------- account
-- Shown on the Account page. The phone number is not verified yet (that
-- needs an SMS provider); time zone is an IANA name, null = follow the phone.
alter table public.profiles
  add column phone text
    check (phone is null or phone ~ '^\+[1-9][0-9]{6,14}$'),
  add column time_zone text
    check (time_zone is null or char_length(time_zone) between 1 and 64),
  add column language text not null default 'en'
    check (language ~ '^[a-z]{2}(-[A-Z]{2})?$');

-- ---------------------------------------------------------------- blocks
-- People I have blocked can't add me to groups or send me invites. The
-- invite thread enforces this when it builds invitations.
create table public.user_blocks (
  blocker_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  -- Name at the time of blocking, so the list still reads well once we no
  -- longer share a group (their profile is then hidden from me).
  blocked_name text not null check (char_length(blocked_name) between 1 and 80),
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

alter table public.user_blocks enable row level security;

create policy "see who you blocked"
  on public.user_blocks for select to authenticated
  using (blocker_id = auth.uid());

create policy "block people you share a group with"
  on public.user_blocks for insert to authenticated
  with check (blocker_id = auth.uid() and public.shares_group_with(blocked_id));

create policy "unblock"
  on public.user_blocks for delete to authenticated
  using (blocker_id = auth.uid());

grant select, insert, delete on public.user_blocks to authenticated;

-- True when either person has blocked the other. For invite and
-- add-member checks.
create or replace function public.is_blocked_between(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.user_blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;

revoke all on function public.is_blocked_between(uuid, uuid) from public, anon;
grant execute on function public.is_blocked_between(uuid, uuid) to authenticated;

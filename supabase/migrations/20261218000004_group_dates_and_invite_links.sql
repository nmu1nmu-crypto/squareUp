-- Optional trip dates on a group ("10-13 Apr" on the group header).
alter table public.groups
  add column start_date date,
  add column end_date date,
  add constraint groups_dates_in_order
    check (end_date is null or (start_date is not null and end_date >= start_date));

-- One shareable link per group (member_id null): anyone with it can join.
-- "Change link" revokes the current one and makes a new one. Links for a
-- placeholder (member_id set) are unaffected.
create unique index invitations_one_open_link_per_group
  on public.invitations (group_id)
  where member_id is null and revoked_at is null;

-- Group links stay valid until changed, rather than the 30-day default.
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
    where group_id = p_group and member_id is null and revoked_at is null;
  end if;
  select token into t from public.invitations
  where group_id = p_group and member_id is null and revoked_at is null
    and expires_at > now();
  if t is null then
    -- An expired open link would block the unique index: retire it first.
    update public.invitations set revoked_at = now()
    where group_id = p_group and member_id is null and revoked_at is null;
    insert into public.invitations (group_id, created_by, expires_at)
    values (p_group, auth.uid(), 'infinity')
    returning token into t;
  end if;
  return t;
end;
$$;

revoke all on function public.group_invite_link(uuid, boolean) from public, anon;
grant execute on function public.group_invite_link(uuid, boolean) to authenticated;

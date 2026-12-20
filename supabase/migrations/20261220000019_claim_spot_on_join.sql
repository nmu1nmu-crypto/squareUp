-- Friends added by name ("placeholders") take over their spot when they join.
--
-- accept_invitation(token, claim_member_id) could already hand a placeholder
-- over, but the app had no way to show who was still unclaimed or to send a
-- link just for one person. These two functions fill that gap.

-- The names a person opening this invite could be: the invite's own
-- placeholder for a per-person link, otherwise every active placeholder in
-- the group. Signed-in callers only, and only for a valid invite.
create or replace function public.invite_placeholders(invite_token text)
returns table (member_id uuid, display_name text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.display_name
  from public.invitations i
  join public.group_members m on m.group_id = i.group_id
  where i.token = invite_token
    and i.revoked_at is null
    and i.expires_at > now()
    and auth.uid() is not null
    and m.user_id is null
    and m.left_at is null
    and (i.member_id is null or m.id = i.member_id)
  order by m.created_at, m.display_name;
$$;

revoke all on function public.invite_placeholders(text) from public, anon;
grant execute on function public.invite_placeholders(text) to authenticated;

-- A link for one placeholder ("Invite Sarah"): whoever opens it becomes
-- Sarah. Reuses the open link for that person if there is one. Single use
-- (accept_invitation revokes it once claimed).
create or replace function public.member_invite_link(p_member uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  gid uuid;
  t text;
begin
  select group_id into gid from public.group_members
  where id = p_member and user_id is null and left_at is null;
  if gid is null then
    raise exception 'That person has already joined' using errcode = '23505';
  end if;
  if not public.is_group_member(gid) then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;
  select token into t from public.invitations
  where member_id = p_member and revoked_at is null and expires_at > now()
  order by created_at desc
  limit 1;
  if t is null then
    insert into public.invitations (group_id, member_id, created_by, expires_at)
    values (gid, p_member, auth.uid(), 'infinity')
    returning token into t;
  end if;
  return t;
end;
$$;

revoke all on function public.member_invite_link(uuid) from public, anon;
grant execute on function public.member_invite_link(uuid) to authenticated;

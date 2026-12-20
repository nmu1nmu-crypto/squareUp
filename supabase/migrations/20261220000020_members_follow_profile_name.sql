-- A friend added by name ("Sue Test") who joins and takes over that spot
-- shows up under their own profile name from then on, and a person's name
-- in every group follows their profile when they change it. Added-by-name
-- people (no account) keep the name they were given.

-- Claiming a spot, or joining: use the account's profile name.
create or replace function public.member_name_from_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  n text;
begin
  if new.user_id is not null
     and (tg_op = 'INSERT' or old.user_id is distinct from new.user_id) then
    select display_name into n from public.profiles where id = new.user_id;
    if n is not null and btrim(n) <> '' then
      new.display_name := left(btrim(n), 80);
    end if;
  end if;
  return new;
end;
$$;

create trigger group_members_name_from_profile
  before insert or update of user_id on public.group_members
  for each row execute function public.member_name_from_profile();

-- Renaming yourself renames you in all your groups.
create or replace function public.profile_name_to_members()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.display_name is distinct from old.display_name
     and btrim(coalesce(new.display_name, '')) <> '' then
    update public.group_members
      set display_name = left(btrim(new.display_name), 80)
    where user_id = new.id and display_name is distinct from left(btrim(new.display_name), 80);
  end if;
  return null;
end;
$$;

create trigger profiles_name_to_members
  after update of display_name on public.profiles
  for each row execute function public.profile_name_to_members();

-- People who already claimed a spot (or renamed themselves) before this.
update public.group_members m
  set display_name = left(btrim(p.display_name), 80)
from public.profiles p
where m.user_id = p.id
  and btrim(coalesce(p.display_name, '')) <> ''
  and m.display_name is distinct from left(btrim(p.display_name), 80);

-- Lets a signed-in person delete their own account (App Store rule 5.1.1(v)).
-- Their profile goes with the auth user (on delete cascade). Their group
-- memberships stay as placeholders under the same name (user_id is set to
-- null), so everyone else's balances still add up. The app removes their
-- avatar file through the Storage API before calling this.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;
  delete from auth.users where id = me;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

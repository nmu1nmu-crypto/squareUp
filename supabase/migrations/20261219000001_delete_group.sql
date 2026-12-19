-- Profile → Settled groups → Delete permanently.
--
-- A plain "delete from groups" can't remove a group with history: the cascade
-- reaches group_members before the expense lines and payments that point at
-- them are gone, so their foreign keys stop it. This deletes in the right
-- order instead. Only the group's owner can do it; the app only offers it for
-- groups with nobody else on squareUp in them.

create or replace function public.delete_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_group_owner(p_group) then
    raise exception 'only the group''s owner can delete it'
      using errcode = '42501';
  end if;
  delete from public.payments where group_id = p_group;
  -- Payer and split lines go with their expenses (on delete cascade).
  delete from public.expenses where group_id = p_group;
  delete from public.groups where id = p_group;
end;
$$;

revoke execute on function public.delete_group(uuid) from public, anon;
grant execute on function public.delete_group(uuid) to authenticated;

-- Deleting an expense: only the person who added it can delete it.
--
-- Deletes stay soft (deleted_at), so the expense still shows in Activity,
-- crossed out, with who deleted it. The balances view already skips rows with
-- deleted_at set, so a deleted expense no longer counts anywhere.

alter table public.expenses
  add column deleted_by uuid references public.profiles (id) on delete set null;
-- Optional reason the person gave when deleting it.
alter table public.expenses
  add column deleted_note text check (char_length(deleted_note) <= 500);
create index expenses_deleted_by_idx on public.expenses (deleted_by);

create or replace function public.guard_expense_delete()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.deleted_at is distinct from old.deleted_at then
    -- auth.uid() is null for the dashboard / service role: allowed.
    if auth.uid() is not null and old.created_by is distinct from auth.uid() then
      raise exception 'only the person who added this expense can delete it'
        using errcode = '42501';
    end if;
    if new.deleted_at is null then
      new.deleted_by := null; -- restored
      new.deleted_note := null;
    else
      new.deleted_by := coalesce(auth.uid(), old.deleted_by);
    end if;
  elsif old.deleted_at is not null then
    raise exception 'a deleted expense cannot be edited'
      using errcode = '23514';
  elsif new.deleted_by is distinct from old.deleted_by
     or new.deleted_note is distinct from old.deleted_note then
    raise exception 'deleted_by and deleted_note are set only when deleting'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger expenses_guard_delete before update on public.expenses
  for each row execute function public.guard_expense_delete();

-- A new expense can't arrive already deleted.
alter policy "members add expenses" on public.expenses
  with check (
    public.is_group_member(group_id)
    and created_by = (select auth.uid())
    and deleted_at is null
    and deleted_by is null
    and deleted_note is null
  );

-- Padel court bookings: where and when, kept with the expense.
--
-- The app shows these fields on Add Expense in Padel groups when the
-- description says "booking". The time is the wall-clock time at the court
-- ("20/12/2027 10:30 - 12:30"), so it is stored as a date plus two times with
-- no time zone: everyone in the group sees the same slot wherever they are.
--
-- No new policies are needed: these are columns on public.expenses, so the
-- existing row-level rules apply (only group members can see, add or edit
-- them).

alter table public.expenses
  add column venue_name text check (char_length(venue_name) between 1 and 200),
  add column venue_address text check (char_length(venue_address) <= 300),
  add column venue_lat double precision check (venue_lat between -90 and 90),
  add column venue_lng double precision check (venue_lng between -180 and 180),
  add column booking_date date,
  add column booking_start time,
  add column booking_end time,
  -- A pin needs both halves, and an address or pin needs a name.
  add constraint expenses_venue_pin
    check ((venue_lat is null) = (venue_lng is null)),
  add constraint expenses_venue_named
    check (venue_name is not null or (venue_address is null and venue_lat is null)),
  -- Times only make sense on a day, and a slot needs both ends.
  add constraint expenses_booking_slot
    check ((booking_start is null) = (booking_end is null)
       and (booking_start is null or booking_date is not null));

-- Same as before, plus the venue and booking slot.
create or replace function public.save_expense(payload jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  eid uuid := (payload ->> 'id')::uuid;
  expected int := (payload ->> 'version')::int;
begin
  if eid is null then
    insert into public.expenses (
      group_id, description, notes, category_id, currency, amount_minor,
      split_method, expense_date,
      venue_name, venue_address, venue_lat, venue_lng,
      booking_date, booking_start, booking_end)
    values (
      (payload ->> 'group_id')::uuid,
      payload ->> 'description',
      payload ->> 'notes',
      coalesce(payload ->> 'category_id', 'general'),
      upper(payload ->> 'currency'),
      (payload ->> 'amount_minor')::bigint,
      coalesce(payload ->> 'split_method', 'equal')::public.split_method,
      coalesce((payload ->> 'expense_date')::date, current_date),
      nullif(trim(payload ->> 'venue_name'), ''),
      nullif(trim(payload ->> 'venue_address'), ''),
      (payload ->> 'venue_lat')::double precision,
      (payload ->> 'venue_lng')::double precision,
      (payload ->> 'booking_date')::date,
      (payload ->> 'booking_start')::time,
      (payload ->> 'booking_end')::time)
    returning id into eid;
  else
    if expected is not null and expected <> (
      select version from public.expenses where id = eid and deleted_at is null) then
      raise exception 'Someone else just changed this expense. Reload to see the latest.'
        using errcode = '40001';
    end if;
    update public.expenses set
      description  = payload ->> 'description',
      notes        = payload ->> 'notes',
      category_id  = coalesce(payload ->> 'category_id', category_id),
      amount_minor = (payload ->> 'amount_minor')::bigint,
      split_method = coalesce(payload ->> 'split_method', split_method::text)::public.split_method,
      expense_date = coalesce((payload ->> 'expense_date')::date, expense_date),
      venue_name    = nullif(trim(payload ->> 'venue_name'), ''),
      venue_address = nullif(trim(payload ->> 'venue_address'), ''),
      venue_lat     = (payload ->> 'venue_lat')::double precision,
      venue_lng     = (payload ->> 'venue_lng')::double precision,
      booking_date  = (payload ->> 'booking_date')::date,
      booking_start = (payload ->> 'booking_start')::time,
      booking_end   = (payload ->> 'booking_end')::time
    where id = eid and deleted_at is null;
    if not found then
      raise exception 'Expense not found' using errcode = 'P0002';
    end if;
    delete from public.expense_payers where expense_id = eid;
    delete from public.expense_splits where expense_id = eid;
  end if;

  insert into public.expense_payers (expense_id, member_id, amount_minor)
  select eid, (p ->> 'member_id')::uuid, (p ->> 'amount_minor')::bigint
  from jsonb_array_elements(payload -> 'payers') p;

  insert into public.expense_splits (expense_id, member_id, owed_minor, percent_bp, shares)
  select eid, (s ->> 'member_id')::uuid, (s ->> 'owed_minor')::bigint,
         (s ->> 'percent_bp')::int, (s ->> 'shares')::int
  from jsonb_array_elements(payload -> 'splits') s;

  set constraints public.expenses_balanced, public.expense_payers_balanced,
    public.expense_splits_balanced immediate;
  return eid;
end;
$$;

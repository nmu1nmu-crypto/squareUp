-- Cancellation emails cross out the booking they cancel.
--
-- Padelstars (Nettla) sends "Court booking cancelled" quoting the booking's
-- own id, which the confirmation shows only in its "Manage" link
-- (app.nettla.co/bookings/<id>), not as its "Reference". So confirmations
-- now keep that id in expenses.booking_ref. A cancellation matches on it
-- (or on external_ref), else on the same court date and start time of an
-- expense the same person added. The expense is soft-deleted with the note
-- "Booking cancelled", so it shows crossed out in Activity and leaves every
-- balance.

alter table public.expenses
  add column if not exists booking_ref text check (char_length(booking_ref) <= 200);
create index if not exists expenses_booking_ref_idx
  on public.expenses (group_id, booking_ref) where booking_ref is not null;

alter table public.email_imports drop constraint if exists email_imports_status_check;
alter table public.email_imports add constraint email_imports_status_check
  check (status in ('added', 'duplicate', 'unreadable', 'gmail_code', 'rejected',
                    'cancelled', 'no_match'));

-- p_email kind may now also be "cancellation" (external_ref, booking_date,
-- booking_start); a booking may carry booking_ref.
create or replace function public.import_booking_email(p_token text, p_email jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  inbox public.email_inboxes;
  kind text := p_email ->> 'kind';
  amount bigint := (p_email ->> 'amount_minor')::bigint;
  ref text := nullif(trim(p_email ->> 'external_ref'), '');
  members uuid[];
  n int;
  splits jsonb;
  eid uuid;
  st text;
  why text := p_email ->> 'detail';
  bdate date := (p_email ->> 'booking_date')::date;
  bstart time := (p_email ->> 'booking_start')::time;
begin
  select * into inbox from public.email_inboxes where token = lower(p_token);
  if not found then
    return jsonb_build_object('status', 'unknown_address');
  end if;
  update public.email_inboxes set last_email_at = now() where id = inbox.id;

  if kind = 'gmail_code' then
    update public.email_inboxes set
      gmail_code = left(p_email ->> 'gmail_code', 40),
      gmail_link = left(p_email ->> 'gmail_link', 1000),
      gmail_code_at = now()
    where id = inbox.id;
    st := 'gmail_code';
  elsif not exists (
    select 1 from public.group_members m
     where m.id = inbox.member_id and m.user_id = inbox.user_id and m.left_at is null
  ) then
    st := 'rejected';
    why := 'You are no longer in this group.';
  elsif kind = 'cancellation' then
    -- The booking system's id first; else the same court time, on an
    -- expense this person added (only they may cross it out).
    select e.id into eid from public.expenses e
     where e.group_id = inbox.group_id and e.deleted_at is null
       and ref is not null and (e.booking_ref = ref or e.external_ref = ref)
     limit 1;
    if eid is null and bdate is not null and bstart is not null then
      select e.id into eid from public.expenses e
       where e.group_id = inbox.group_id and e.deleted_at is null
         and e.created_by = inbox.user_id
         and e.booking_date = bdate and e.booking_start = bstart
       order by e.created_at desc
       limit 1;
    end if;
    if eid is null then
      st := 'no_match';
      why := 'No booking in this group matches this cancellation.';
    else
      perform set_config('request.jwt.claims',
        jsonb_build_object('sub', inbox.user_id, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', inbox.user_id::text, true);
      begin
        update public.expenses
           set deleted_at = now(), deleted_note = 'Booking cancelled'
         where id = eid;
        st := 'cancelled';
        why := null;
      exception when insufficient_privilege then
        -- Someone else added it; only they can delete it.
        st := 'no_match';
        why := 'That booking was added by someone else, so they need to delete it.';
      end;
    end if;
  elsif kind <> 'booking' or amount is null or amount <= 0 then
    st := 'unreadable';
    why := coalesce(why, 'Could not find the price in this email.');
  elsif ref is not null and exists (
    select 1 from public.expenses e
     where e.group_id = inbox.group_id and e.external_ref = ref and e.deleted_at is null
  ) then
    st := 'duplicate';
    select e.id into eid from public.expenses e
     where e.group_id = inbox.group_id and e.external_ref = ref and e.deleted_at is null;
  else
    -- Act as the person who owns this address, so the expense, its
    -- activity entry and push notifications look exactly as if they had
    -- added it in the app.
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', inbox.user_id, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', inbox.user_id::text, true);
    perform set_config('squareup.external_ref', coalesce(ref, ''), true);

    -- Everyone currently in the group, in join order; the first people get
    -- the odd pennies (largest remainder, ties to first listed).
    select array_agg(m.id order by m.created_at, m.id) into members
      from public.group_members m
     where m.group_id = inbox.group_id and m.left_at is null;
    n := cardinality(members);
    select jsonb_agg(jsonb_build_object(
             'member_id', members[i],
             'owed_minor', amount / n + case when i <= amount % n then 1 else 0 end))
      into splits
      from generate_series(1, n) i;

    eid := public.save_expense(jsonb_build_object(
      'group_id', inbox.group_id,
      'description', left(coalesce(nullif(trim(p_email ->> 'description'), ''), 'Booking'), 140),
      'notes', left(p_email ->> 'notes', 2000),
      'category_id', coalesce(
        (select c.id from public.categories c where c.id = p_email ->> 'category_id'),
        'general'),
      'currency', coalesce(upper(p_email ->> 'currency'),
        (select g.default_currency from public.groups g where g.id = inbox.group_id)),
      'amount_minor', amount,
      'split_method', 'equal',
      'expense_date', p_email ->> 'expense_date',
      'venue_name', left(p_email ->> 'venue_name', 200),
      'venue_address', left(p_email ->> 'venue_address', 300),
      'booking_date', p_email ->> 'booking_date',
      'booking_start', p_email ->> 'booking_start',
      'booking_end', p_email ->> 'booking_end',
      'payers', jsonb_build_array(jsonb_build_object(
        'member_id', inbox.member_id, 'amount_minor', amount)),
      'splits', splits));
    perform set_config('squareup.external_ref', '', true);
    if nullif(trim(p_email ->> 'booking_ref'), '') is not null then
      update public.expenses set booking_ref = left(trim(p_email ->> 'booking_ref'), 200)
       where id = eid;
    end if;
    st := 'added';
    why := null;
  end if;

  insert into public.email_imports (inbox_id, from_name, subject, status, expense_id, detail)
  values (inbox.id, left(p_email ->> 'from_name', 200), left(p_email ->> 'subject', 300),
          st, eid, left(why, 500));

  -- Keep the last 50 per address.
  delete from public.email_imports
   where inbox_id = inbox.id and id not in (
     select id from public.email_imports where inbox_id = inbox.id
      order by received_at desc, id desc limit 50);

  return jsonb_build_object('status', st, 'expense_id', eid);
end;
$$;

revoke all on function public.import_booking_email(text, jsonb) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.import_booking_email(text, jsonb) to service_role;
  end if;
end $$;

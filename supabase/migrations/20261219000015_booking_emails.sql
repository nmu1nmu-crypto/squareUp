-- Add bookings by forwarding emails.
--
-- Each person gets their own private forwarding address for each group, such
-- as abc123+k7m2q9xw4p@inbound.postmarkapp.com. Booking confirmations sent
-- there (by hand, or by a Gmail filter that forwards them automatically)
-- arrive at the email-inbound Edge Function, which reads the price, date,
-- venue and reference and calls import_booking_email() below. The expense is
-- added to the group as paid by that person, split equally between everyone
-- in the group, exactly as if they had added it in the app.
--
-- The part before the + comes from the Vault secret inbound_email_address
-- (the inbound address of the email service), so it can change without an
-- app update. Until it is set, the app says forwarding isn't ready yet.

-- ---------------------------------------------------------------------------
-- Same booking twice = one expense
-- ---------------------------------------------------------------------------

alter table public.expenses
  add column external_ref text check (char_length(external_ref) between 1 and 200);

create unique index expenses_external_ref_once
  on public.expenses (group_id, external_ref)
  where external_ref is not null and deleted_at is null;

-- save_expense() doesn't know about external_ref, so import_booking_email()
-- passes it in a transaction setting that this picks up on insert. Setting
-- it after the insert would log a second "expense updated" activity.
create or replace function public.expense_external_ref()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.external_ref is null then
    new.external_ref := nullif(current_setting('squareup.external_ref', true), '');
  end if;
  return new;
end;
$$;

create trigger expenses_external_ref before insert on public.expenses
  for each row execute function public.expense_external_ref();

-- ---------------------------------------------------------------------------
-- Forwarding addresses
-- ---------------------------------------------------------------------------

create table public.email_inboxes (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  member_id uuid not null references public.group_members (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- The part after the +. Lower case so email clients that change case
  -- still match. 10 characters from 32 = about 10^15 guesses.
  token text not null unique check (token ~ '^[a-z0-9]{10}$'),
  created_at timestamptz not null default now(),
  last_email_at timestamptz,
  -- Gmail sends a code to a new forwarding address before it will forward
  -- to it. We keep the latest one so the app can show it.
  gmail_code text,
  gmail_link text,
  gmail_code_at timestamptz,
  unique (group_id, user_id)
);

-- What happened to each email, newest first in the app.
create table public.email_imports (
  id bigint generated always as identity primary key,
  inbox_id uuid not null references public.email_inboxes (id) on delete cascade,
  received_at timestamptz not null default now(),
  from_name text check (char_length(from_name) <= 200),
  subject text check (char_length(subject) <= 300),
  -- added: became an expense. duplicate: that booking is already there.
  -- unreadable: no price found. gmail_code: Gmail's confirmation email.
  -- rejected: the person isn't in the group any more.
  status text not null
    check (status in ('added', 'duplicate', 'unreadable', 'gmail_code', 'rejected')),
  expense_id uuid references public.expenses (id) on delete set null,
  detail text check (char_length(detail) <= 500)
);
create index email_imports_inbox_idx on public.email_imports (inbox_id, received_at desc);

alter table public.email_inboxes enable row level security;
alter table public.email_imports enable row level security;

-- Only you can see your own addresses and what arrived at them. Nobody can
-- write to them directly: the RPCs below and the Edge Function do that.
create policy "own inboxes" on public.email_inboxes
  for select to authenticated using (user_id = (select auth.uid()));
create policy "own imports" on public.email_imports
  for select to authenticated using (exists (
    select 1 from public.email_inboxes i
    where i.id = inbox_id and i.user_id = (select auth.uid())));

revoke all on public.email_inboxes, public.email_imports from anon;
revoke insert, update, delete on public.email_inboxes, public.email_imports
  from authenticated;

-- ---------------------------------------------------------------------------
-- The service's own inbound address, from Vault
-- ---------------------------------------------------------------------------

create or replace function public.inbound_email_address()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s text;
begin
  select decrypted_secret into s
    from vault.decrypted_secrets where name = 'inbound_email_address';
  return nullif(trim(s), '');
end;
$$;

-- The email-inbound function only accepts calls that carry this secret (the
-- email service is given a webhook URL with ?key=<secret>). Service role only.
create or replace function public.inbound_webhook_secret()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s text;
begin
  select decrypted_secret into s
    from vault.decrypted_secrets where name = 'inbound_webhook_secret';
  return s;
end;
$$;

-- ---------------------------------------------------------------------------
-- my_booking_inbox: your forwarding address for a group (made on first ask)
-- ---------------------------------------------------------------------------

create or replace function public.my_booking_inbox(p_group uuid, p_new boolean default false)
returns table (
  address text,
  gmail_code text,
  gmail_link text,
  gmail_code_at timestamptz,
  last_email_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  mid uuid;
  inbox public.email_inboxes;
  base text := public.inbound_email_address();
  alphabet constant text := 'abcdefghjkmnpqrstuvwxyz23456789';
  tok text;
begin
  select m.id into mid from public.group_members m
   where m.group_id = p_group and m.user_id = uid and m.left_at is null;
  if mid is null then
    raise exception 'Not a member of this group' using errcode = '42501';
  end if;

  if p_new then
    delete from public.email_inboxes where group_id = p_group and user_id = uid;
  end if;
  select * into inbox from public.email_inboxes
   where group_id = p_group and user_id = uid;
  if not found then
    loop
      select string_agg(substr(alphabet, 1 + (get_byte(b, i) % length(alphabet)), 1), '')
        into tok
        from (select extensions.gen_random_bytes(10) b) r,
             generate_series(0, 9) i;
      begin
        insert into public.email_inboxes (group_id, member_id, user_id, token)
        values (p_group, mid, uid, tok)
        returning * into inbox;
        exit;
      exception when unique_violation then
        -- Astronomically unlikely; try another token.
      end;
    end loop;
  end if;

  return query select
    case when base is null then null
         else split_part(base, '@', 1) || '+' || inbox.token || '@' || split_part(base, '@', 2)
    end,
    inbox.gmail_code, inbox.gmail_link, inbox.gmail_code_at, inbox.last_email_at;
end;
$$;

revoke all on function public.my_booking_inbox(uuid, boolean) from public, anon;
grant execute on function public.my_booking_inbox(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- import_booking_email: called by the email-inbound Edge Function only
-- ---------------------------------------------------------------------------
--
-- p_email holds what the function read from the email:
--   {kind: "booking" | "gmail_code" | "unreadable",
--    from_name, subject, detail,
--    description, notes, category_id, currency, amount_minor, expense_date,
--    venue_name, venue_address, booking_date, booking_start, booking_end,
--    external_ref, gmail_code, gmail_link}
-- Returns {status, expense_id?}.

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

revoke all on function public.inbound_email_address() from public, anon, authenticated;
revoke all on function public.inbound_webhook_secret() from public, anon, authenticated;
revoke all on function public.import_booking_email(text, jsonb) from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.inbound_email_address() to service_role;
    grant execute on function public.inbound_webhook_secret() to service_role;
    grant execute on function public.import_booking_email(text, jsonb) to service_role;
  end if;
end $$;

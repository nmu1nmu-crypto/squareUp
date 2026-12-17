-- Helper functions, integrity triggers and RPCs.

-- ---------------------------------------------------------------------------
-- Membership helpers (security definer so RLS policies can call them without
-- recursing into group_members' own policies).
-- ---------------------------------------------------------------------------

create or replace function public.is_group_member(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid
      and m.user_id = auth.uid()
      and m.left_at is null
  );
$$;

create or replace function public.is_group_owner(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = gid
      and m.user_id = auth.uid()
      and m.left_at is null
      and m.role = 'owner'
  );
$$;

-- Do the current user and `other` share at least one group?
create or replace function public.shares_group_with(other uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.group_members me
    join public.group_members them on them.group_id = me.group_id
    where me.user_id = auth.uid() and me.left_at is null
      and them.user_id = other
  );
$$;

-- ---------------------------------------------------------------------------
-- updated_at
-- ---------------------------------------------------------------------------

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();
create trigger groups_touch before update on public.groups
  for each row execute function public.touch_updated_at();
create trigger expenses_touch before update on public.expenses
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- New auth user -> profile
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name, settle_currency)
  values (
    new.id,
    coalesce(
      nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
      nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
      nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
      'Friend'
    ),
    -- The app can pass the device's currency at sign-up (email link).
    case when new.raw_user_meta_data ->> 'settle_currency' ~ '^[A-Z]{3}$'
         then new.raw_user_meta_data ->> 'settle_currency' else 'GBP' end
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- New group -> creator becomes owner member
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_group()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by is not null then
    insert into public.group_members (group_id, user_id, display_name, role)
    select new.id, p.id, p.display_name, 'owner'
    from public.profiles p where p.id = new.created_by;
  end if;
  return new;
end;
$$;

create trigger on_group_created
  after insert on public.groups
  for each row execute function public.handle_new_group();

-- ---------------------------------------------------------------------------
-- Integrity: payers/splits must be members of the expense's group, and both
-- must add up to the expense total. Checked at commit (deferred) so an expense
-- and its rows can be written in any order inside one transaction.
-- ---------------------------------------------------------------------------

create or replace function public.check_line_member()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from public.expenses e
    join public.group_members m on m.group_id = e.group_id
    where e.id = new.expense_id and m.id = new.member_id
  ) then
    raise exception 'Member % is not in this expense''s group', new.member_id
      using errcode = '23503';
  end if;
  return new;
end;
$$;

create trigger expense_payers_member_check
  before insert or update on public.expense_payers
  for each row execute function public.check_line_member();
create trigger expense_splits_member_check
  before insert or update on public.expense_splits
  for each row execute function public.check_line_member();

create or replace function public.check_expense_balanced()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  eid uuid;
  total bigint;
  paid bigint;
  owed bigint;
begin
  if tg_table_name = 'expenses' then
    eid := new.id;
  elsif tg_op = 'DELETE' then
    eid := old.expense_id;
  else
    eid := new.expense_id;
  end if;

  select e.amount_minor into total from public.expenses e where e.id = eid;
  if total is null then
    return null; -- expense deleted in the same transaction
  end if;

  select coalesce(sum(amount_minor), 0) into paid
    from public.expense_payers where expense_id = eid;
  select coalesce(sum(owed_minor), 0) into owed
    from public.expense_splits where expense_id = eid;

  if paid <> total then
    raise exception 'Payers add up to % but the expense is %', paid, total
      using errcode = '23514';
  end if;
  if owed <> total then
    raise exception 'Shares add up to % but the expense is %', owed, total
      using errcode = '23514';
  end if;
  return null;
end;
$$;

create constraint trigger expenses_balanced
  after insert or update of amount_minor on public.expenses
  deferrable initially deferred
  for each row execute function public.check_expense_balanced();
create constraint trigger expense_payers_balanced
  after insert or update or delete on public.expense_payers
  deferrable initially deferred
  for each row execute function public.check_expense_balanced();
create constraint trigger expense_splits_balanced
  after insert or update or delete on public.expense_splits
  deferrable initially deferred
  for each row execute function public.check_expense_balanced();

-- Group and currency of an expense cannot change after creation (it would
-- silently move money between ledgers). Delete and re-add instead.
create or replace function public.freeze_expense_ledger()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.group_id <> old.group_id or new.currency <> old.currency then
    raise exception 'An expense''s group and currency cannot be changed'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger expenses_freeze_ledger before update on public.expenses
  for each row execute function public.freeze_expense_ledger();

-- ---------------------------------------------------------------------------
-- Activity feed
-- ---------------------------------------------------------------------------

create or replace function public.log_expense_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
begin
  if tg_op = 'INSERT' then
    k := 'expense_added';
  elsif new.deleted_at is not null and old.deleted_at is null then
    k := 'expense_deleted';
  elsif new.deleted_at is null and old.deleted_at is not null then
    k := 'expense_restored';
  else
    k := 'expense_updated';
  end if;
  insert into public.activity (group_id, actor_id, kind, expense_id, summary)
  values (
    new.group_id, auth.uid(), k, new.id,
    jsonb_build_object(
      'description', new.description,
      'amount_minor', new.amount_minor,
      'currency', new.currency
    )
  );
  return null;
end;
$$;

create trigger expenses_activity after insert or update on public.expenses
  for each row execute function public.log_expense_activity();

create or replace function public.log_payment_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.activity (group_id, actor_id, kind, payment_id, summary)
  values (
    new.group_id, auth.uid(),
    case when tg_op = 'INSERT' then 'payment_added'
         when new.deleted_at is not null then 'payment_deleted'
         else 'payment_updated' end,
    new.id,
    jsonb_build_object(
      'from_member_id', new.from_member_id,
      'to_member_id', new.to_member_id,
      'amount_minor', new.amount_minor,
      'currency', new.currency
    )
  );
  return null;
end;
$$;

create trigger payments_activity after insert or update on public.payments
  for each row execute function public.log_payment_activity();

create or replace function public.log_member_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.activity (group_id, actor_id, kind, summary)
    values (new.group_id, auth.uid(),
      case when new.user_id is null then 'placeholder_added' else 'member_joined' end,
      jsonb_build_object('member_id', new.id, 'display_name', new.display_name));
  elsif old.user_id is null and new.user_id is not null then
    insert into public.activity (group_id, actor_id, kind, summary)
    values (new.group_id, auth.uid(), 'placeholder_claimed',
      jsonb_build_object('member_id', new.id, 'display_name', new.display_name));
  elsif old.left_at is null and new.left_at is not null then
    insert into public.activity (group_id, actor_id, kind, summary)
    values (new.group_id, auth.uid(), 'member_left',
      jsonb_build_object('member_id', new.id, 'display_name', new.display_name));
  end if;
  return null;
end;
$$;

create trigger group_members_activity after insert or update on public.group_members
  for each row execute function public.log_member_activity();

-- ---------------------------------------------------------------------------
-- RPC: save an expense with its payers and splits in one call.
--
-- Runs as the caller (security invoker) so every row still passes RLS.
-- payload:
-- {
--   "id": null | uuid,            -- null to create
--   "group_id": uuid,
--   "description": text, "notes": text, "category_id": text,
--   "currency": "GBP", "amount_minor": 1000, "split_method": "equal",
--   "expense_date": "2026-12-17",
--   "payers": [{"member_id": uuid, "amount_minor": 1000}],
--   "splits": [{"member_id": uuid, "owed_minor": 334, "percent_bp": null, "shares": null}]
-- }
-- ---------------------------------------------------------------------------

create or replace function public.save_expense(payload jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  eid uuid := (payload ->> 'id')::uuid;
begin
  if eid is null then
    insert into public.expenses (
      group_id, description, notes, category_id, currency, amount_minor,
      split_method, expense_date)
    values (
      (payload ->> 'group_id')::uuid,
      payload ->> 'description',
      payload ->> 'notes',
      coalesce(payload ->> 'category_id', 'general'),
      upper(payload ->> 'currency'),
      (payload ->> 'amount_minor')::bigint,
      coalesce(payload ->> 'split_method', 'equal')::public.split_method,
      coalesce((payload ->> 'expense_date')::date, current_date))
    returning id into eid;
  else
    update public.expenses set
      description  = payload ->> 'description',
      notes        = payload ->> 'notes',
      category_id  = coalesce(payload ->> 'category_id', category_id),
      amount_minor = (payload ->> 'amount_minor')::bigint,
      split_method = coalesce(payload ->> 'split_method', split_method::text)::public.split_method,
      expense_date = coalesce((payload ->> 'expense_date')::date, expense_date)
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

  -- Run the deferred "does it add up" checks now so the caller gets a clear
  -- error from this function rather than at commit.
  set constraints public.expenses_balanced, public.expense_payers_balanced,
    public.expense_splits_balanced immediate;
  return eid;
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: preview and accept an invitation.
-- ---------------------------------------------------------------------------

-- Lets someone with a link see what they are joining before they accept.
create or replace function public.preview_invitation(invite_token text)
returns table (group_id uuid, group_name text, member_count bigint, placeholder_name text)
language sql
stable
security definer
set search_path = ''
as $$
  select g.id, g.name,
    (select count(*) from public.group_members m
      where m.group_id = g.id and m.left_at is null),
    ph.display_name
  from public.invitations i
  join public.groups g on g.id = i.group_id
  left join public.group_members ph on ph.id = i.member_id
  where i.token = invite_token
    and i.revoked_at is null
    and i.expires_at > now();
$$;

create or replace function public.accept_invitation(
  invite_token text,
  claim_member_id uuid default null
)
returns uuid -- the caller's group_members.id
language plpgsql
security definer
set search_path = ''
as $$
declare
  inv public.invitations;
  uid uuid := auth.uid();
  existing uuid;
  target uuid;
begin
  if uid is null then
    raise exception 'Sign in first' using errcode = '28000';
  end if;

  select * into inv from public.invitations
  where token = invite_token and revoked_at is null and expires_at > now()
  for update;
  if not found then
    raise exception 'This invite link is invalid or has expired' using errcode = 'P0002';
  end if;

  -- Already in the group: just make sure they are active.
  select id into existing from public.group_members
  where group_id = inv.group_id and user_id = uid;
  if existing is not null then
    update public.group_members set left_at = null where id = existing;
    return existing;
  end if;

  -- Claim a placeholder: the invite's own, or one the user picked from the
  -- group's placeholders ("I'm Sarah").
  target := coalesce(inv.member_id, claim_member_id);
  if target is not null then
    update public.group_members
      set user_id = uid, left_at = null
    where id = target and group_id = inv.group_id and user_id is null
    returning id into existing;
    if existing is null then
      raise exception 'That person has already joined' using errcode = '23505';
    end if;
    -- A placeholder invite is single use.
    if inv.member_id is not null then
      update public.invitations set revoked_at = now() where id = inv.id;
    end if;
    return existing;
  end if;

  insert into public.group_members (group_id, user_id, display_name)
  select inv.group_id, p.id, p.display_name from public.profiles p where p.id = uid
  returning id into existing;
  return existing;
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: leave a group. Your history stays (as an inactive member) so the
-- group's balances still add up.
-- ---------------------------------------------------------------------------

create or replace function public.leave_group(gid uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.group_members set left_at = now()
  where group_id = gid and user_id = auth.uid() and left_at is null;
$$;

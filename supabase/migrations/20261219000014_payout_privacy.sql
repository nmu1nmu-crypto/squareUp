-- Tighter privacy for Get paid details.
--
-- 1. Bank details move out of payout_methods into payout_bank, encrypted
--    with pgcrypto using a key kept in Supabase Vault (secret name
--    'payout_bank_key'). The table has no read policy: the only way in is
--    the functions below, so backups, the dashboard and the API only ever
--    see ciphertext.
-- 2. bank_details_for(user) returns someone's bank details only to
--    themselves, or to a person who currently owes them money in a group
--    they are both still in.
-- 3. Monzo / Revolut / PayPal usernames stay readable by group mates, but
--    only while both people are still in the group.
--
-- Before applying on a new project, create the key once:
--   select vault.create_secret(encode(extensions.gen_random_bytes(32), 'base64'),
--                              'payout_bank_key');

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- helpers

-- Do the current user and `other` share a group they are both still in?
create or replace function public.shares_active_group_with(other uuid)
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
      and them.user_id = other and them.left_at is null
  );
$$;

-- Does the current user owe `payee` money right now? True when, in a group
-- they are both still in, the caller's balance is negative and the payee's
-- is positive in the same currency (the settle-up suggestions only ever
-- run from debtors to creditors).
create or replace function public.owes_user(payee uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.group_members me
    join public.group_members them
      on them.group_id = me.group_id and them.user_id = payee
     and them.left_at is null
    join public.member_balances mb
      on mb.group_id = me.group_id and mb.member_id = me.id
     and mb.balance_minor < 0
    join public.member_balances tb
      on tb.group_id = me.group_id and tb.member_id = them.id
     and tb.currency = mb.currency and tb.balance_minor > 0
    where me.user_id = auth.uid() and me.left_at is null
  );
$$;

create or replace function public.payout_bank_key()
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  k text;
begin
  select decrypted_secret into k
    from vault.decrypted_secrets where name = 'payout_bank_key';
  if k is null then
    raise exception 'payout_bank_key is missing from Vault';
  end if;
  return k;
end;
$$;
revoke all on function public.payout_bank_key() from public, anon, authenticated;

-- ---------------------------------------------------------------- bank

create table public.payout_bank (
  user_id uuid primary key default auth.uid()
    references public.profiles (id) on delete cascade,
  -- pgp_sym_encrypt of {"name":..,"sort_code":..,"account_number":..}
  details_enc bytea not null,
  updated_at timestamptz not null default now()
);
alter table public.payout_bank enable row level security;
-- No policies: nobody reads or writes this table directly.
revoke all on public.payout_bank from anon, authenticated;

create or replace function public.set_my_bank_details(
  p_account_name text, p_sort_code text, p_account_number text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n text := btrim(p_account_name);
  s text := regexp_replace(p_sort_code, '[\s-]', '', 'g');
  a text := regexp_replace(p_account_number, '\s', '', 'g');
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if char_length(n) not between 1 and 80 then
    raise exception 'Enter the name on the account';
  end if;
  if s !~ '^[0-9]{6}$' then raise exception 'Sort code must be six digits'; end if;
  if a !~ '^[0-9]{8}$' then raise exception 'Account number must be eight digits'; end if;
  insert into public.payout_bank (user_id, details_enc)
  values (
    auth.uid(),
    extensions.pgp_sym_encrypt(
      jsonb_build_object('name', n, 'sort_code', s, 'account_number', a)::text,
      public.payout_bank_key())
  )
  on conflict (user_id) do update
    set details_enc = excluded.details_enc, updated_at = now();
end;
$$;

create or replace function public.clear_my_bank_details()
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.payout_bank where user_id = auth.uid();
$$;

-- Someone's bank details, for paying them. Empty unless the caller is that
-- person or currently owes them money.
create or replace function public.bank_details_for(p_user uuid)
returns table (account_name text, sort_code text, account_number text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  d jsonb;
begin
  if auth.uid() is null then return; end if;
  if p_user is distinct from auth.uid() and not public.owes_user(p_user) then
    return;
  end if;
  select extensions.pgp_sym_decrypt(b.details_enc, public.payout_bank_key())::jsonb
    into d
    from public.payout_bank b where b.user_id = p_user;
  if d is null then return; end if;
  account_name := d->>'name';
  sort_code := d->>'sort_code';
  account_number := d->>'account_number';
  return next;
end;
$$;

revoke all on function public.set_my_bank_details(text, text, text) from public, anon;
revoke all on function public.clear_my_bank_details() from public, anon;
revoke all on function public.bank_details_for(uuid) from public, anon;
revoke all on function public.owes_user(uuid) from public, anon;
grant execute on function public.set_my_bank_details(text, text, text) to authenticated;
grant execute on function public.clear_my_bank_details() to authenticated;
grant execute on function public.bank_details_for(uuid) to authenticated;
grant execute on function public.owes_user(uuid) to authenticated;
grant execute on function public.shares_active_group_with(uuid) to authenticated;

-- Move any bank details saved in plain text, then forbid them there.
insert into public.payout_bank (user_id, details_enc)
select user_id,
       extensions.pgp_sym_encrypt(
         jsonb_build_object('name', account_name, 'sort_code', sort_code,
                            'account_number', account_number)::text,
         public.payout_bank_key())
  from public.payout_methods where kind = 'bank'
on conflict (user_id) do nothing;
delete from public.payout_methods where kind = 'bank';
alter table public.payout_methods
  add constraint payout_methods_no_bank check (kind <> 'bank');

-- ---------------------------------------------------------------- handles

drop policy "own and group mates see payout methods" on public.payout_methods;
create policy "own and active group mates see payout methods"
  on public.payout_methods for select to authenticated
  using (user_id = auth.uid() or public.shares_active_group_with(user_id));

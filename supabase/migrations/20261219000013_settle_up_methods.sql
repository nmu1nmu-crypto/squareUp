-- Settle up with payment links.
--
-- 1. payout_methods: how each person likes to get paid (Monzo, Revolut,
--    PayPal usernames, or UK bank details). Only the owner can change them.
--    People who share a group with the owner can read them, so the app can
--    build a pay link with the amount filled in. Nobody else can.
-- 2. payments.method: how a payment was made, shown in Activity.

create table public.payout_methods (
  user_id uuid not null default auth.uid()
    references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('monzo', 'revolut', 'paypal', 'bank')),
  -- Monzo / Revolut / PayPal username, without the domain or @.
  handle text check (handle ~ '^[A-Za-z0-9._-]{1,40}$'),
  -- UK bank transfer.
  account_name text check (char_length(account_name) between 1 and 80),
  sort_code text check (sort_code ~ '^[0-9]{6}$'),
  account_number text check (account_number ~ '^[0-9]{8}$'),
  updated_at timestamptz not null default now(),
  primary key (user_id, kind),
  check (
    (kind = 'bank' and handle is null
      and account_name is not null and sort_code is not null
      and account_number is not null)
    or
    (kind <> 'bank' and handle is not null
      and account_name is null and sort_code is null and account_number is null)
  )
);

alter table public.payout_methods enable row level security;

create policy "own and group mates see payout methods"
  on public.payout_methods for select to authenticated
  using (user_id = auth.uid() or public.shares_group_with(user_id));
create policy "own payout methods insert"
  on public.payout_methods for insert to authenticated
  with check (user_id = auth.uid());
create policy "own payout methods update"
  on public.payout_methods for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own payout methods delete"
  on public.payout_methods for delete to authenticated
  using (user_id = auth.uid());

create trigger payout_methods_touch
  before update on public.payout_methods
  for each row execute function public.touch_updated_at();

alter table public.payments
  add column method text
    check (method in ('cash', 'bank', 'monzo', 'revolut', 'paypal', 'other'));

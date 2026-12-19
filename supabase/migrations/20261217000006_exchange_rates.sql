-- Daily exchange rates, used only to *display* balances and suggest settle-up
-- payments in each person's settle currency. Expenses and payments always
-- keep their original currency and exact amount.
--
-- Filled once a day by the refresh-exchange-rates Edge Function from
-- Frankfurter (https://frankfurter.dev): free, no API key, central-bank data.

create table public.exchange_rates (
  currency public.currency_code primary key,
  -- How many units of `currency` one US dollar buys.
  per_usd numeric(30, 12) not null check (per_usd > 0),
  rate_date date not null,
  updated_at timestamptz not null default now()
);

insert into public.exchange_rates (currency, per_usd, rate_date)
values ('USD', 1, current_date);

alter table public.exchange_rates enable row level security;

create policy "rates are readable by signed-in users"
  on public.exchange_rates for select to authenticated using (true);
-- Only the Edge Function (service role, which bypasses RLS) writes rates.
revoke insert, update, delete on public.exchange_rates from authenticated, anon;
revoke all on public.exchange_rates from anon;

-- People can change their own settle currency (column-level grant keeps them
-- from touching anything else they shouldn't).
comment on column public.profiles.settle_currency is
  'Currency this person sees balances in and settles up in.';

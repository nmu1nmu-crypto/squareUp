-- squareUp core schema.
--
-- Conventions
--   * Money is bigint minor units (pence/cents) plus a 3-letter currency code.
--     Never numeric/float. Splits are computed in the app with the
--     largest-remainder rule; the database only checks they add up.
--   * Expenses and payments refer to group_members.id, not user ids, so a
--     friend who is not on the app yet (a "placeholder" member with
--     user_id = null) can take part and claim their history later.
--   * Rows are soft-deleted (deleted_at) so the activity feed and undo work.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

create type public.split_method as enum ('equal', 'percentage', 'exact', 'shares');
create type public.member_role as enum ('owner', 'member');

create domain public.currency_code as text
  check (value ~ '^[A-Z]{3}$');

-- ---------------------------------------------------------------------------
-- Profiles (one per auth user)
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 80),
  avatar_path text,
  -- Currency this person sees all balances in and settles up in.
  settle_currency public.currency_code not null default 'GBP',
  -- True until the person picks one themselves; while true the app sets it
  -- from the country the app was installed in.
  settle_currency_auto boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Groups and members
-- ---------------------------------------------------------------------------

create table public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 80),
  description text check (char_length(description) <= 500),
  image_path text,
  default_currency public.currency_code not null default 'GBP',
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  archived_at timestamptz
);

create table public.group_members (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  -- null = placeholder: someone who is not on squareUp (yet).
  user_id uuid references public.profiles (id) on delete set null,
  display_name text not null check (char_length(display_name) between 1 and 80),
  -- Optional, lets us suggest claiming a placeholder when that person signs up.
  email text check (email is null or email ~ '^[^@\s]+@[^@\s]+$'),
  role public.member_role not null default 'member',
  created_at timestamptz not null default now(),
  -- Left the group. Their history stays so balances still add up.
  left_at timestamptz,
  unique (group_id, id)
);
create unique index group_members_one_per_user
  on public.group_members (group_id, user_id) where user_id is not null;
create index group_members_user_idx on public.group_members (user_id);

-- ---------------------------------------------------------------------------
-- Categories (system-wide defaults; group-specific ones later)
-- ---------------------------------------------------------------------------

create table public.categories (
  id text primary key check (id ~ '^[a-z_]+$'),
  name text not null,
  icon text not null,            -- Material symbol name used by the app
  sort_order int not null default 0
);

insert into public.categories (id, name, icon, sort_order) values
  ('general',       'General',         'receipt_long',   0),
  ('food',          'Food & drink',    'restaurant',     10),
  ('groceries',     'Groceries',       'shopping_cart',  20),
  ('transport',     'Transport',       'directions_car', 30),
  ('accommodation', 'Accommodation',   'hotel',          40),
  ('entertainment', 'Entertainment',   'confirmation_number', 50),
  ('utilities',     'Bills & utilities','bolt',          60),
  ('rent',          'Rent',            'home',           70),
  ('shopping',      'Shopping',        'shopping_bag',   80),
  ('travel',        'Travel',          'flight',         90),
  ('sport',         'Sport',           'sports_golf',    100),
  ('gifts',         'Gifts',           'redeem',         110),
  ('other',         'Other',           'more_horiz',     999);

-- ---------------------------------------------------------------------------
-- Expenses
-- ---------------------------------------------------------------------------

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  description text not null check (char_length(description) between 1 and 140),
  notes text check (char_length(notes) <= 2000),
  category_id text not null default 'general' references public.categories (id),
  currency public.currency_code not null,
  amount_minor bigint not null check (amount_minor > 0),
  split_method public.split_method not null default 'equal',
  expense_date date not null default current_date,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index expenses_group_idx on public.expenses (group_id, expense_date desc)
  where deleted_at is null;

-- Who paid. Several rows = several payers.
create table public.expense_payers (
  expense_id uuid not null references public.expenses (id) on delete cascade,
  member_id uuid not null references public.group_members (id),
  amount_minor bigint not null check (amount_minor > 0),
  primary key (expense_id, member_id)
);

-- Who owes what. owed_minor is the final, already-rounded share.
create table public.expense_splits (
  expense_id uuid not null references public.expenses (id) on delete cascade,
  member_id uuid not null references public.group_members (id),
  owed_minor bigint not null check (owed_minor >= 0),
  -- The input that produced owed_minor, kept so the split can be edited.
  percent_bp int check (percent_bp between 0 and 10000), -- 100 = 1%
  shares int check (shares >= 0),
  primary key (expense_id, member_id)
);
create index expense_splits_member_idx on public.expense_splits (member_id);
create index expense_payers_member_idx on public.expense_payers (member_id);

-- ---------------------------------------------------------------------------
-- Payments (settling up)
-- ---------------------------------------------------------------------------

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  from_member_id uuid not null,
  to_member_id uuid not null,
  currency public.currency_code not null,
  amount_minor bigint not null check (amount_minor > 0),
  paid_on date not null default current_date,
  note text check (char_length(note) <= 500),
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (from_member_id <> to_member_id),
  foreign key (group_id, from_member_id) references public.group_members (group_id, id),
  foreign key (group_id, to_member_id) references public.group_members (group_id, id)
);
create index payments_group_idx on public.payments (group_id) where deleted_at is null;

-- ---------------------------------------------------------------------------
-- Receipts (files live in the "receipts" storage bucket)
-- ---------------------------------------------------------------------------

create table public.receipts (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null references public.expenses (id) on delete cascade,
  -- Path inside the bucket: <group_id>/<expense_id>/<file name>
  storage_path text not null unique,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Invitations (share link; optionally tied to a placeholder to claim)
-- ---------------------------------------------------------------------------

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  -- Random, URL-safe token used in the share link (122 bits of randomness).
  token text not null unique default replace(gen_random_uuid()::text, '-', ''),
  -- If set, accepting the invite turns this placeholder into the new user.
  member_id uuid,
  created_by uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days',
  revoked_at timestamptz,
  foreign key (group_id, member_id) references public.group_members (group_id, id) on delete cascade
);

-- ---------------------------------------------------------------------------
-- Activity feed (written by triggers; drives notifications later)
-- ---------------------------------------------------------------------------

create table public.activity (
  id bigint generated always as identity primary key,
  group_id uuid not null references public.groups (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  kind text not null, -- expense_added, expense_updated, expense_deleted, payment_added, member_joined, ...
  expense_id uuid references public.expenses (id) on delete set null,
  payment_id uuid references public.payments (id) on delete set null,
  summary jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index activity_group_idx on public.activity (group_id, created_at desc);

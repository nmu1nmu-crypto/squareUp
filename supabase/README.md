# squareUp database

Postgres schema for Supabase, as plain SQL migrations.

| Migration | What it does |
|---|---|
| `…01_core_schema.sql` | Tables: profiles, groups, group_members (incl. placeholders), categories, expenses, expense_payers, expense_splits, payments, receipts, invitations, activity |
| `…02_functions_and_triggers.sql` | Profile on sign-up, creator becomes owner, "does it add up" checks, activity feed, `save_expense`, `preview_invitation`, `accept_invitation`, `leave_group` |
| `…03_balances_view.sql` | `member_balances`: net balance per member per currency |
| `…04_row_level_security.sql` | Who can see and change what |
| `…05_storage.sql` | Private buckets for receipts, group images and avatars |
| `…06_exchange_rates.sql` | Daily exchange rates (read-only for users) |

## Key rules

* **Money is integer minor units** (`bigint` pence/cents) plus a currency code.
  The app splits amounts with the largest-remainder rule
  (`packages/squared_core`); the database refuses any expense whose payers or
  shares don't add up exactly to the total.
* **Original amounts never change.** An expense in euros stays in euros,
  to the cent. Each person has a **settle currency** (`profiles.settle_currency`,
  defaulting to the currency of the country the app was installed in), and the
  app converts balances into it at the latest daily rate for display and for
  "who pays whom". Payments are recorded in the currency actually paid.
* **Exchange rates** come from [Frankfurter](https://frankfurter.dev) (free,
  no key, central-bank data) via the `refresh-exchange-rates` Edge Function.
* **Placeholders.** A `group_members` row with `user_id = null` is a friend
  who isn't on squareUp yet. Expenses point at member rows, so when that friend
  accepts an invite and claims the placeholder, their history comes with them.
* **Row-level security** is on for every table. You only see groups you are
  an active member of. Real users can only join through an invite
  (`accept_invitation`); nobody can edit their own role or claim someone else
  by editing a row. Expenses and payments are soft-deleted (`deleted_at`).
* **Leaving a group** keeps your history (balances must still add up); you
  just stop seeing it. Deleting your account turns your memberships into
  placeholders for the same reason.

## Tests

`tests/rls_test.sql` signs in as different users and checks what each can see
and do (54 checks). It runs on plain Postgres with small stand-ins for
Supabase's `auth` and `storage` schemas, so CI doesn't need Docker:

```sh
PGHOST=localhost PGUSER=postgres ./supabase/tests/run_local.sh
```

## Applying to a hosted project

When a Supabase project exists:

```sh
supabase link --project-ref <ref>
supabase db push
```

Deploy the rates updater and run it daily:

```sh
supabase secrets set CRON_SECRET=<a long random string>
supabase functions deploy refresh-exchange-rates --no-verify-jwt
```

The function refuses any call without that secret.

Then in the SQL editor (pg_cron + pg_net extensions enabled), schedule it:

```sql
select cron.schedule('refresh-exchange-rates', '15 6 * * *', $$
  select net.http_post(
    url := 'https://<project-ref>.supabase.co/functions/v1/refresh-exchange-rates',
    headers := jsonb_build_object('x-cron-secret', '<the same secret>')
  );
$$);
```

Then in the dashboard: Authentication > URL configuration > add
`app.squared://login-callback` as a redirect URL, and enable the Apple
provider once there is an Apple Developer account.

# squareUp database

Postgres schema for Supabase, as plain SQL migrations.

| Migration | What it does |
|---|---|
| `…01_core_schema.sql` | Tables: profiles, groups, group_members (incl. placeholders), categories, expenses, expense_payers, expense_splits, payments, receipts, invitations, activity |
| `…02_functions_and_triggers.sql` | Profile on sign-up, creator becomes owner, "does it add up" checks, activity feed, `save_expense`, `preview_invitation`, `accept_invitation`, `leave_group` |
| `…03_balances_view.sql` | `member_balances`: net balance per member per currency |
| `…04_row_level_security.sql` | Who can see and change what |
| `…05_storage.sql` | Private buckets for receipts, group images and avatars |

## Key rules

* **Money is integer minor units** (`bigint` pence/cents) plus a currency code.
  The app splits amounts with the largest-remainder rule
  (`packages/squared_core`); the database refuses any expense whose payers or
  shares don't add up exactly to the total.
* **Balances are per currency.** There is no conversion; a group can owe you
  £48 and €40 at the same time.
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
and do (47 checks). It runs on plain Postgres with small stand-ins for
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

Then in the dashboard: Authentication > URL configuration > add
`app.squared://login-callback` as a redirect URL, and enable the Apple
provider once there is an Apple Developer account.

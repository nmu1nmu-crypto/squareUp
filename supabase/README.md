# squareUp365 database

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
  who isn't on squareUp365 yet. Expenses point at member rows, so when that friend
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

## Sign in with Apple: disconnecting

Apple requires that deleting an account also disconnects Sign in with Apple.
When someone who signed in with Apple deletes their account on an iPhone,
Apple's sheet shows once more, and the app sends its one-time code to the
`revoke-apple` Edge Function, which swaps it for a token and revokes it. No
Apple token is stored. If that fails, or on Android and the web (no native
Apple sheet), the account is still deleted and the app says how to remove
squareUp365 in the person's Apple Account.

Setup, once:

1. Apple: developer.apple.com > Certificates, IDs & Profiles > Keys: a key
   with **Sign in with Apple** ticked and `app.squareup.split` as its primary
   App ID. The key used for the website's Apple sign-in works.
2. Supabase > Edge Functions > Secrets: `APPLE_SIGNIN_KEY_ID` and
   `APPLE_SIGNIN_PRIVATE_KEY` (the whole .p8 file). The team ID comes from
   `APNS_TEAM_ID`, or set `APPLE_TEAM_ID`.
3. Deploy: `supabase functions deploy revoke-apple`

Tests: `deno test supabase/functions/revoke-apple`. If Apple refuses, the
reason is in the function's logs.

## Push notifications

When someone adds, edits or deletes an expense (or records a payment, or
joins), everyone else in the group gets a phone notification (iPhone and
Android), and the bell in the app shows a badge until it's opened. Changes
made with nobody signed in (a fix run on the database) send nothing and
don't count on the badge (migration `20261220000018`).

How it works: a new `activity` row fires `queue_push()` (migration
`20261218000011_push_notifications.sql`), which POSTs `{activity_id}` with
pg_net to the `send-push` Edge Function. That function reads
`push_targets()` (other members, their phones, their on/off switches and the
unread count for the app icon badge) and sends iPhones straight to Apple
(APNs, token auth, no Firebase) and Android phones through Firebase Cloud
Messaging (HTTP v1). A platform whose secrets aren't set is skipped.

Setup, once:

1. Apple: developer.apple.com > Certificates, IDs & Profiles > Keys > +,
   tick **Apple Push Notifications service (APNs)**, Continue, Register,
   download `AuthKey_XXXXXXXXXX.p8` (it can only be downloaded once) and note
   its Key ID. (The TestFlight workflow turns on the Push Notifications
   capability for the app by itself.)
2. Supabase > Edge Functions > Secrets: `APNS_KEY_ID`, `APNS_TEAM_ID` and
   `APNS_PRIVATE_KEY` (the whole .p8 file, including the BEGIN/END lines).
3. Deploy: `supabase functions deploy send-push --no-verify-jwt`
4. Tell the database where to send, in the SQL editor (send-push reads the
   same webhook secret back from Vault, so it's only set here):

```sql
select vault.create_secret('https://<project-ref>.supabase.co/functions/v1/send-push', 'push_function_url');
select vault.create_secret(encode(gen_random_bytes(32), 'hex'), 'push_webhook_secret');
```

Until step 4 nothing is sent and nothing breaks. TestFlight and App Store
builds use Apple's production push service; for an Xcode debug build set
`APNS_SANDBOX=true`.

Android (Firebase Cloud Messaging, free), once:

1. console.firebase.google.com > Add project (Analytics not needed).
2. Add app > Android, package name `app.squareup.split`, download
   `google-services.json`.
3. GitHub > repo Settings > Secrets and variables > Actions > New repository
   secret `GOOGLE_SERVICES_JSON` = the whole file. The Android release build
   reads it (app/android/app/build.gradle.kts); without it Android builds
   simply have no push. For local builds put the file at
   `app/android/app/google-services.json` (git-ignored).
4. Firebase > Project settings > Service accounts > Generate new private
   key. Supabase > Edge Functions > Secrets: `FCM_SERVICE_ACCOUNT_JSON` = the
   whole downloaded file. Then redeploy `send-push`.

## Settle-up notices and end-of-trip reminders

**Settle-ups.** Recording a settle-up in the app calls `record_settlement()`
(migration `20261219000017_settle_notices.sql`): all its payments (one per
group when settling across groups) are saved together, linked to one
`settlements` row holding a breakdown the app wrote (each person's paid /
share / net when simplified, or the bills behind a person-to-person debt).
Everyone it touches gets that breakdown by push and email: the person on the
other side and, when simplified, anyone who came out square because the
payment went around them. They don't also get the plain "X recorded a
payment" push.

**Reminders.** pg_cron runs `queue_settle_reminders()` hourly. The day after a
group's end date (from 9am in each person's time zone, up to 3 days late if a
run was missed), everyone still owing or owed in it gets one push and email:
"You owe Ann €46.67" or "Ben owes you €46.67, we've sent them a reminder
too". Groups without an end date are never reminded. Sent reminders are kept
in `settle_reminders`, so nobody gets two.

Both go through `send-push` (`{"settlement_id"}` / `{"reminders": true}`);
wording lives in `functions/send-push/notices.ts`
(`deno test supabase/functions/send-push/notices_test.ts`). The
"Settle-ups and new members" switch covers both; "Email me too"
(`profiles.notify_email`) turns the emails off.

Email setup (once): create a free [Resend](https://resend.com) account
(3,000 emails a month), add and verify a domain you own, then add Edge
Function secrets `RESEND_API_KEY` and `EMAIL_FROM` (for example
`squareUp365 <hello@your-domain>`). Without them pushes still go out and
emails are skipped.

Email changes (Account > Email): turn **off** Authentication > Providers >
Email > "Secure email change", so only the new address has to confirm. People
who signed in with Apple often can't read the old address (a private relay
or an unused mailbox), and with it on the change never completes. Also set
Authentication > SMTP to Resend (host `smtp.resend.com`, port 465, user
`resend`, password = the Resend API key, sender `info@squareup365.com`) so
confirmation links don't hit Supabase's built-in sender's few-an-hour limit.

## Reports

"Report" in the app (on a person, an expense or a group) calls
`report_content()` (migration `20261222000021_content_reports.sql`). It saves
a row in `content_reports` with a copy of what was reported, then `send-push`
(`{"report_id"}`, wording in `functions/send-push/report.ts`) emails it to
`REPORTS_EMAIL`, or info@squareup365.com if that secret isn't set. Replying to
the email answers the person who reported it. App users can't read reports.
Rows with `emailed_at` null never reached the inbox; set `resolved_at` once
dealt with. Apple expects a quick answer, so aim for within 24 hours.

## Booking emails

Group menu → Booking emails gives each person a private address per group,
like `<hash>+k7m2q9xw4p@inbound.postmarkapp.com`. Booking confirmations sent
there (by hand, or by a Gmail filter) become expenses paid by that person,
split equally between everyone in the group, with the venue, date, times and
booking reference filled in. The same reference is never added twice.

How it fits together:

- Postmark (free Developer plan, 100 emails a month, no domain needed)
  receives the email and posts it as JSON to the `email-inbound` Edge
  Function. The part after the `+` arrives as `MailboxHash`.
- `functions/email-inbound/parse.ts` reads the email (tests:
  `deno test supabase/functions/email-inbound/parse_test.ts`).
- `public.import_booking_email()` adds the expense as the address owner, so
  the activity entry and push notifications look as if they added it in the app.
- Gmail's forwarding confirmation email is recognised and its code is shown
  on the Booking emails screen, because nobody can open that mailbox.

Setup (once):

1. Run migration `20261219000015_booking_emails.sql`.
2. Create a Postmark account and a server. In its Default Inbound Stream,
   copy the inbound address (`<hash>@inbound.postmarkapp.com`).
3. Store it and a webhook secret in Vault (SQL editor):

   ```sql
   select vault.create_secret('<hash>@inbound.postmarkapp.com', 'inbound_email_address');
   select vault.create_secret(encode(extensions.gen_random_bytes(24), 'hex'), 'inbound_webhook_secret');
   select 'https://<project-ref>.supabase.co/functions/v1/email-inbound?key=' || decrypted_secret
     from vault.decrypted_secrets where name = 'inbound_webhook_secret';
   ```

4. Deploy the function (`supabase functions deploy email-inbound`;
   `verify_jwt = false` is in config.toml) and paste the URL from step 3 into
   the inbound stream's Webhook URL in Postmark.

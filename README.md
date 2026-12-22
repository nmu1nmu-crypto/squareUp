# squareUp365

_(Repository name: squared. The app was renamed to squareUp365 because "Squared" is taken on the App Store.)_

A modern, ad-free app for splitting costs with friends and family.
iOS and Android, built with Flutter and Supabase.

> Splitting money with friends should not feel like accounting.

## What's here

| Folder | What it is |
|---|---|
| [`app/`](app) | The Flutter app: Home, Group and Add Expense screens, Modern Apple theme (light and dark), Apple and email sign-in. Runs in **demo mode** with sample data until a Supabase project is connected. |
| [`packages/squared_core/`](packages/squared_core) | The money maths, in pure Dart: integer pence, the rounding rule, per-currency balances and "who pays whom" settle-up. |
| [`supabase/`](supabase) | Database schema as migrations, with row-level security so people only see their own groups, plus tests for those rules. |

## MVP decisions

* Money is stored in whole pence (cents), never decimals. Splits use the
  largest-remainder rule, so £10 between three is £3.34 + £3.33 + £3.33.
* Expenses can be in **any currency** and keep their exact original amount.
  Each person picks a **settle currency** (defaulting to their country's) and
  sees every balance, and every settle-up suggestion, in it, converted at
  daily rates from [Frankfurter](https://frankfurter.dev) (free, no key).
* Friends who aren't on the app can be added as placeholders and claim their
  history when they join via an invite link.
* "Settle up" suggests the fewest payments, and "Mark as paid" records them.
* The + button adds to your most recently created group.
* One theme (Modern Apple) with automatic dark mode. Midnight and Playful later.
* Sign-in: Apple and email magic link. Google can follow.

## Getting started

```sh
cd app && flutter run            # demo mode
```

See [`app/README.md`](app/README.md) to connect a Supabase project and
[`supabase/README.md`](supabase/README.md) for the database.

## Still to do before a beta

Supabase project + `supabase db push`, Apple Developer account for Sign in
with Apple, create-group and invite screens, receipt photo upload, push
notifications (FCM/APNs) from the activity feed, crash reporting, privacy
policy and in-app account deletion (required by both stores).

## Releasing

Cloud builds to TestFlight and Google Play, and the one-time setup they need: [docs/RELEASING.md](docs/RELEASING.md).

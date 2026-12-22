# squareUp365 app (Flutter)

## Run it

```sh
flutter pub get
flutter run                      # demo mode: sample data, no backend needed
```

To use a real Supabase project, copy `config/example.json` to
`config/dev.json`, fill in the project URL and publishable key
(Supabase dashboard > Project Settings > API Keys), then:

```sh
flutter run --dart-define-from-file=config/dev.json
```

`config/*.json` is git-ignored. The publishable key is safe to ship in the
app; row-level security in the database protects the data.

## Layout

```
lib/
  main.dart                 picks demo mode or Supabase from the config
  src/app.dart              routes (go_router) and theme
  src/theme.dart            "Modern Apple" theme, light + dark
  src/auth/                 Apple + email magic-link sign-in
  src/data/                 models, repository interface, demo + Supabase
  src/screens/              Home, Group, Add Expense
  src/widgets/common.dart   cards, avatars, coloured balances
```

All money maths (rounding, balances, settle-up) lives in
`../packages/squared_core` and is shared with the tests.

## Tests

```sh
flutter test
```

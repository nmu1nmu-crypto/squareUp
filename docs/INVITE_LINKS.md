# Invite links

Invite links look like `https://squareup365.com/join/<token>`, served by the
website's Node server (`website/server.js`). Links sent before 20 Dec 2026
used `squareup-split.pages.dev`, which still works and still opens the app.

> Never use `squareup.pages.dev`. That Cloudflare Pages name belongs to
> someone else (it showed a gambling site), not to squareUp365.

## How it works

- `site/join.html` is the page a link opens in a browser. It shows the group
  name (Supabase `preview_invitation`, anon), an **Open in squareUp365** button
  (`app.squared://open/join/<token>`) and store links. `site/_redirects`
  serves every `/join/*` path from it.
- `site/.well-known/apple-app-site-association` (iOS universal links) and
  `site/.well-known/assetlinks.json` (Android app links) tell phones that have
  the app to open `/join/*` links in it directly. `site/fill-app-links.sh`
  fills them in when `.github/workflows/site-deploy.yml` publishes the site.
- In the app, `/join/:token` opens `JoinGroupScreen` (Join group calls
  `accept_invitation`). If you're signed out, you sign in first and then
  land on the join screen.
- The host is set once: dart-define / repository variable `INVITE_HOST`
  (default `squareup365.com`). `squareup.pages.dev` is refused everywhere:
  the app falls back to the default and the iOS build fails. The iOS entitlement
  (`applinks:`) and the Android intent filter use the same value in CI.

## Setup (once)

1. Cloudflare account, API token and secrets: see
   [STORE_SUBMISSION.md](STORE_SUBMISSION.md) step 2 (`CLOUDFLARE_API_TOKEN`,
   `CLOUDFLARE_ACCOUNT_ID`, variable `SUPPORT_EMAIL`).
2. Actions › **Deploy website** › Run workflow. Check the log: the project
   must be served at `squareup-split.pages.dev`. If Cloudflare added a suffix
   (e.g. `squareup-split-abc.pages.dev`), set the repository variable
   `INVITE_HOST` to that host and rebuild both apps.
3. Already set and reused: secret `APPLE_TEAM_ID`, the Android keystore
   secrets, and the variables `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY`.
4. Later, once the app is on Google Play: copy the **App signing key
   certificate SHA-256** (Play Console › App integrity › App signing) into
   the repository variable `PLAY_SIGNING_SHA256` and run Deploy website again.
   Optional: `APP_STORE_URL` once the App Store listing is live.

Associated Domains is switched on for the App ID by `fastlane ios prepare`.
iOS fetches the association file when the app is installed, so reinstall the
TestFlight build after the site is first published.

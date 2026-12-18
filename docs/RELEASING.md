# Releasing squareUp

Builds run in the cloud on GitHub Actions, so no Mac is needed. After the
one-time setup below, every merge to `main` builds the app and sends it to
TestFlight (iPhone) and Google Play internal testing (Android).

| Workflow | What it does | Runner |
| --- | --- | --- |
| `iOS to TestFlight` | Builds, signs and uploads to TestFlight | macOS |
| `Android to Google Play` | Builds a signed `.aab`, keeps it as a download, uploads to Play internal testing | Linux |
| `Create Android upload key (run once)` | Makes the Android signing key | Linux |
| `Create iOS signing certificate (run once a year)` | Makes a lasting Apple Distribution certificate | Linux |

App ID on both stores: **`app.squareup.split`** (permanent once registered).

Secrets go in GitHub: repo **Settings › Secrets and variables › Actions ›
New repository secret**
(<https://github.com/nmu1nmu-crypto/squared/settings/secrets/actions>).
Paste values exactly, with nothing added.

## iPhone (TestFlight)

1. **Create an App Store Connect API key.** App Store Connect › Users and
   Access › Integrations › App Store Connect API › Team Keys › **+**. Name it
   `squareUp CI`, access **Admin**. Admin is needed because Apple only lets
   Admin keys use its cloud signing, which is what lets the build sign
   itself without certificates. Download the `.p8` file (Apple only allows
   this once) and note the **Key ID** and the **Issuer ID** shown above the
   list.
2. **Find your Team ID.** <https://developer.apple.com/account> › Membership
   details › Team ID (10 characters).
3. **Add four GitHub secrets:**
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID
   - `ASC_KEY_P8`: open the `.p8` file in a text editor and paste all of it,
     including the `BEGIN` and `END` lines
   - `APPLE_TEAM_ID`: the Team ID
4. **Run the iOS workflow once.** Actions › iOS to TestFlight › Run workflow.
   It registers `app.squareup.split` with Apple, then stops and asks you to
   create the app. (This takes about a minute.)
5. **Create the app record.** App Store Connect › Apps › **+** › New App:
   iOS, name `squareUp` (if taken, try `squareUp: Split Bills`), primary
   language English (UK), bundle ID `app.squareup.split`, SKU `squareup`.
6. **Run the iOS workflow again.** About 20 minutes later the build appears in
   App Store Connect › TestFlight (Apple processes it for 10-30 minutes).
7. **Add yourself as a tester (once).** TestFlight › Internal Testing › **+**,
   make a group, add yourself, and turn on automatic distribution. Install
   Apple's TestFlight app on your iPhone and accept the invite. Every later
   build then arrives automatically.

8. **Stop the "certificate revoked" emails (optional, recommended).** Until
   this is done, each iOS build makes a temporary signing certificate and
   revokes it afterwards, and Apple emails you about it. It's harmless, but
   noisy. Actions › Create iOS signing certificate › Run workflow. Download
   the `ios-signing-certificate` artifact, copy the two values in it into
   GitHub secrets `IOS_DIST_CERT_PASSWORD` and `IOS_DIST_CERT_P12`, then
   delete the artifact. The certificate lasts a year; Apple emails before it
   expires, and you run the workflow again then.

## Android (Google Play)

1. **Create a Google Play developer account** at
   <https://play.google.com/console/signup>. One-off US$25 fee plus identity
   verification, which can take a few days. New personal accounts must run a
   closed test with at least 12 testers for 14 days before the app can go
   public; internal testing (up to 100 testers) has no such wait.
2. **Make the Android signing key** (easiest on a computer). Actions › Create
   Android upload key (run once) › Run workflow. Open the finished run,
   download the `android-upload-key` artifact, and copy the two values in it
   into GitHub secrets `ANDROID_KEYSTORE_PASSWORD` and
   `ANDROID_KEYSTORE_BASE64`. Then delete the artifact on that run page.
3. **Build once.** Actions › Android to Google Play › Run workflow. Download
   the `squareUp-android-…` artifact; inside is `app-release.aab`.
4. **Create the app in Play Console** (All apps › Create app, name
   `squareUp`, app, free). Then Test and release › Testing › Internal testing
   › Create new release, accept Play App Signing, upload that `.aab` by hand
   (Google requires the very first upload to be manual), add testers' emails,
   and roll it out.
5. **Let GitHub upload future builds.**
   - In Google Cloud console (<https://console.cloud.google.com>) create a
     project, enable the **Google Play Android Developer API**, create a
     service account, and download a **JSON key** for it.
   - In Play Console › Users and permissions › Invite new users, invite the
     service account's email, give it access to squareUp with "Release to
     testing tracks".
   - Add GitHub secret `PLAY_SERVICE_ACCOUNT_JSON` with the whole JSON file.
   - Add a repository **variable** (Variables tab, not Secrets)
     `PLAY_RELEASE_STATUS` = `completed`, so new builds go straight to
     testers instead of waiting as drafts.

## Connecting the real backend later

Until these are set, store builds run in demo mode with sample data. When the
Supabase project exists, add two repository **variables** (they are designed
to be public, so not secrets): `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.

## Costs

- GitHub Actions: the repo is private, so the free plan's 2,000 minutes a
  month apply and macOS minutes count 10x. An iOS build takes about 15-20
  macOS minutes, so roughly 10 iPhone builds a month are free; Android builds
  are cheap. If the limit gets tight, turn off the `push` trigger in
  `ios-testflight.yml` and run it by hand.
- Apple: covered by the existing developer membership.
- Google Play: US$25 once.

## Going live on the stores

See [STORE_SUBMISSION.md](STORE_SUBMISSION.md) for the website, review
account, privacy answers and listing text.

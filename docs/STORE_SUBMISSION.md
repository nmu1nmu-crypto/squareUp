# Submitting squareUp365 to the App Store and Google Play

What the app already does to meet store rules:

| Rule | Where |
| --- | --- |
| In-app account deletion (Apple 5.1.1(v), Google Play) | Profile › Delete account (`delete_my_account()` in the database) |
| Web page for deleting an account (Google Play) | <https://squareup365.com/delete-account> |
| Privacy policy, in the store listing and inside the app | <https://squareup365.com/privacy>; Profile › Privacy › Privacy policy |
| Support page | <https://squareup365.com/support>; Profile › Help › Contact support |
| Sign in with Apple, offered alongside Google (Apple 4.8) | Sign-in screen |
| Reporting and blocking (Apple 1.2) | Report: tap a person's photo, tap an expense someone else added, or a group's ... menu › Report group. Block: tap a person's photo; Profile › Account › Manage your blocklist. Reports are saved in `content_reports` and emailed to info@squareup365.com |
| A way for reviewers to sign in | "Sign in with a password" on the sign-in screen |
| Encryption export question | `ITSAppUsesNonExemptEncryption = false` in `Info.plist` |
| Android target API 36 | Flutter's default `targetSdk` |
| No ads, no tracking, no analytics SDKs | Nothing to declare for App Tracking Transparency |

Version 1.0 is **iPhone only, portrait**. Apple needs one set of iPhone
screenshots at the largest size and scales it for the others. iPhone Duo
screenshots become required in April 2027 for apps built with the iOS 27.1 SDK.

**Backups:** the live Supabase project is on the free plan, which has no
automatic backups, so `site/delete-account.html` says we hold none. After an
upgrade to Pro (daily backups, kept 7 days), change that line and
`site/privacy.html` to say so.

**Wording rule:** never promise "no paid plan", "no limits", "free forever" or
"every feature is free", in the app, on the website, in emails or in the
stores, so a paid plan stays possible later. "Free to download" is fine on
the website. Leave prices out of store text and images (Apple 2.3.7).

Store images are in the project files under `squareup-store/`: `iphone-6.3/`
(1206×2622, the size App Store Connect asks for), `iphone-6.9/` (1320×2868), `android-phone/` (1080×1920), `play-feature-graphic.png`
(1024×500) and `play-icon-512.png`. The app screens in them come from
`app/test/store_screens_test.dart`, which says how to remake them.

## 1. Before you submit

1. **Review account.** In Supabase: Authentication › Users. If there is no
   review account yet: Add user › Create new user, email
   `review@squareup365.com` (no email is sent), a strong password, tick **Auto
   Confirm User**.
2. **Give it some data.** On your iPhone, sign out, tap "Sign in with a
   password", use the review account, create two groups and add a few
   expenses. Then sign back in as yourself.
3. **Use the right build.** Submit the newest TestFlight build, made after the
   wording changes and the Sign in with Apple change were merged. Open it once
   and check that signing in, adding an expense, settling up and Report work.

## 2. App Store Connect (iPhone)

App Store Connect › Apps › squareUp365.

**General › App Information**
- Name: `squareUp365`, the same as the name under the icon.
- Subtitle: `Split bills with friends`
- Category: Finance (secondary: Travel)
- Content rights: "Yes, it contains, shows or accesses third-party content"
  and you have the rights (group cover photos are Unsplash-licensed).
- Age rating: answer "No" / "None" to violence, sexual content, gambling,
  medical, ads, web access and the rest. For the capability questions:
  - Social media: **No**. There is no public feed, and nothing can be found or
    shared beyond a private group.
  - Messaging and chat: **No**. People can add notes, not chat.
  - User-generated content: read Apple's definition beside the question. It is
    about content shown widely to other users; squareUp365's stays inside private
    groups, so **No**. If the wording covers private sharing too, answer Yes.

**Business › Compliance › Digital Services Act:** Apple asks whether you are a
"trader" before the app can be sold in the EU. A trader's address or PO box,
phone number and email are shown on the EU App Store page. This is a legal
declaration only you can make: a hobby app may not count, but planning to
charge, or running it as a business, points to "trader".

**Pricing and Availability:** price Free, all countries. A subscription can be
added later without a new app.

**App Privacy** (Get Started › "Yes, we collect data"). For every type below
choose: purpose **App Functionality**, **linked to the user**, **not used for
tracking**.

| Apple's type | Why |
| --- | --- |
| Contact Info: Name, Email Address, Phone Number | Account; the phone number is optional |
| Financial Info: Payment Info | Optional bank name, account number and sort code under Get paid |
| Financial Info: Other Financial Info | Expenses, balances, Monzo / Revolut / PayPal usernames |
| User Content: Emails or Text Messages | Booking emails people choose to forward |
| User Content: Photos or Videos | Receipts, group covers, profile photos |
| User Content: Customer Support | Reports people send with the Report button |
| User Content: Other User Content | Group names, notes, names of people added |
| Identifiers: User ID | Account |
| Identifiers: Device ID | The notification token for the phone |

Do **not** tick Contacts: the phone's contacts are shown on the phone and never
uploaded. Do not tick Location, Browsing History, Usage Data or Diagnostics.

Privacy Policy URL: `https://squareup365.com/privacy`

**iOS App › 1.0 Prepare for Submission**
- Screenshots: upload the seven files from `squareup-store/iphone-6.3/`, in
  order, to the iPhone screenshot slot.
- Promotional text: `Track shared costs in any currency and settle up with the
  fewest payments. No ads.`
- Description:

  > squareUp365 is the simple way to split costs with friends, housemates and
  > travel buddies. No ads.
  >
  > • Add an expense in seconds and split it equally, by percentage, by exact
  >   amounts, or item by item from the bill
  > • Groups for trips, house bills, dinners, sports and nights out
  > • Expenses in any currency, with balances shown in yours
  > • The fewest payments to settle everyone up, even across groups
  > • Pay a friend with their Monzo, Revolut or PayPal link, copy their bank
  >   details, or record cash
  > • Add friends by name or from your contacts, and invite them with a link
  > • Forward a padel booking email and the expense adds itself
  > • Receipt photos, notes, search and spending charts
  > • Reminders when it's time to settle up
  > • Download your expenses as Excel or CSV
  > • Dark mode and Face ID lock
  >
  > Your groups are private: only the people in a group can see its expenses.
  > squareUp365 keeps the record and never holds or moves your money.

- Keywords: `split,bills,expenses,group,trip,roommates,share,costs,iou,settle,travel,friends`
- Support URL: `https://squareup365.com/support`
- Marketing URL: `https://squareup365.com`
- Copyright: `2026 <your name>`
- Build: the newest TestFlight build.
- App Review Information: your name, phone and email; sign-in required ✓,
  with the review account's username and password. Notes:

  > Sign in: on the first screen tap "Sign in with a password" and use the
  > account above. Sign in with Apple also works.
  > Account deletion: Profile › Delete account.
  > squareUp365 records shared expenses between friends. It does not hold, move
  > or process money and is not a financial service. "Settle up" opens the
  > friend's own payment link in another app, or shows their bank details.
  > Contacts are optional: they are listed on the phone so you can pick who to
  > add, and are never uploaded.
  > Content is visible only inside private groups. Tap a person's photo in a
  > group to report or block them. Tap an expense someone else added to report
  > it, or use the group's ... menu › Report group. Reports reach us by email
  > at info@squareup365.com, and we can remove content and accounts.

- Version Release: **Manually release this version**, so you pick the moment.
- Then **Add for Review** › **Submit to App Review**.

**If Apple rejects it**, the reason appears under App Review in App Store
Connect. Reply there or fix and resubmit; it does not count against the app.

**Once approved:** press **Release This Version**. The website's App Store
links and the banner on squareup365.com start working by themselves.

## 3. Google Play Console (Android)

The Play account is a verified **organisation** account, so the 12-tester,
14-day closed test (only for personal accounts made after Nov 2023) does not
apply: an internal test is enough before sending to Production review.

Package name: `app.squareup.split` (permanent). Version name comes from
`pubspec.yaml`; version code is the "Android to Google Play" run number.

**First upload** (Test and release › Testing › Internal testing): upload the
`.aab` from that workflow run's artifact by hand (Google requires the first
one to be manual) and accept **Play App Signing** with a Google-generated
key. Then, from Test and release › App integrity › App signing:
- **SHA-1 of the app signing key** → Google Cloud console (project
  670014183051) › APIs & Services › Credentials › Create OAuth client ID ›
  Android, package `app.squareup.split`. Without it, Google sign-in fails on
  installs from Play. (Optionally a second Android client with the upload
  key's SHA-1, for builds installed straight from GitHub.)
- **SHA-256 of the app signing key** → GitHub repo variable
  `PLAY_SIGNING_SHA256`, then re-run the website deploy, so invite links open
  the app (`/.well-known/assetlinks.json`).

**Push on Android** needs Firebase: add an Android app `app.squareup.split`
to a Firebase project (the existing Google Cloud project works), put its
`google-services.json` contents in the GitHub secret `GOOGLE_SERVICES_JSON`,
and a Firebase service-account key in the Supabase secret
`FCM_SERVICE_ACCOUNT_JSON`. Builds without the secret work, just without
push.

**Later uploads by CI:** a Google Cloud service account with access to the
app in Play Console › Users and permissions; its JSON key goes in the GitHub
secret `PLAY_SERVICE_ACCOUNT_JSON`, and repo variable `PLAY_RELEASE_STATUS`
= `completed` once the app has been rolled out once.

**Store listing** (Grow › Store presence › Main store listing)
- App name: `squareUp365: Split Bills` (30 characters max)
- Short description: `Split costs with friends. Simple, with no ads.`
- Full description: same as the App Store one.
- App icon: `play-icon-512.png`; feature graphic: `play-feature-graphic.png`;
  phone screenshots: `squareup-store/android-phone/`.
- Category: Finance. Contact email: `info@squareup365.com`. Website:
  `https://squareup365.com`.

**App content** (Policy › App content)
- Privacy policy: `https://squareup365.com/privacy`
- App access: "All or some functionality is restricted" › add the review
  account's email and password, with the note "Tap 'Sign in with a
  password' on the first screen."
- Ads: No ads. Advertising ID: No (no ads or analytics SDKs; if Play flags
  the AD_ID permission in the bundle, tell us before answering).
- Content rating: category "Utility, productivity, communication or
  other", answer No to everything.
- Target audience: 18 and over (keeps the app out of the Families rules).
- Data safety:
  - Collects data: Yes. Shared with third parties: No. Encrypted in
    transit: Yes. Users can request deletion: Yes. Delete account URL:
    `https://squareup365.com/delete-account`.
  - Personal info: Name, Email address, User IDs, Phone number. Financial
    info: User payment info (optional bank details under Get paid), Other
    financial info. Messages: Emails (booking emails people forward).
    Photos and videos: Photos. App activity: Other user-generated content.
    (this covers reports people send too). Device or other IDs: the
    notification token. **Contacts: tick it.** The address book is read on
    the phone, but the name of a contact someone picks is saved as a group
    member (phone numbers and emails are not uploaded). For each: collected, not shared,
    processing not ephemeral, optional except Email and User IDs (required),
    purpose **App functionality** and **Account management**.
- Financial features: "My app doesn't provide any financial features"
  (squareUp365 only records debts between friends; it moves no money).
- Government app: No. Health: none.

**Release:** once the internal build works on a phone (sign in with Google,
Apple and email, open an invite link), Test and release › Production ›
Create new release › add the same build from the library › Send for review.
Countries: all, or start with the UK.

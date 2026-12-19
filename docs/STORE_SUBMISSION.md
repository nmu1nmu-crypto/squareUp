# Submitting squareUp to the App Store and Google Play

What the app already does to meet store rules:

| Rule | Where |
| --- | --- |
| In-app account deletion (Apple 5.1.1(v), Google Play) | Profile › Delete account (`delete_my_account()` in the database) |
| Web page for deleting an account (Google Play) | `site/delete-account.html` → <https://squareup-split.pages.dev/delete-account> |
| Privacy policy, in the store listing and inside the app | `site/privacy.html`; Profile › Privacy › Privacy policy |
| Support page | `site/support.html`; Profile › Help › Contact support |
| Sign in with Apple, offered alongside Google (Apple 4.8) | Sign-in screen |
| A way for reviewers to sign in | "Sign in with a password" on the sign-in screen |
| Encryption export question | `ITSAppUsesNonExemptEncryption = false` in `Info.plist` |
| Android target API 36 (needed for new apps from 31 Aug 2026) | Flutter's default `targetSdk` |
| No ads, no tracking, no analytics SDKs | Nothing to declare for App Tracking Transparency |

Version 1.0 is **iPhone only, portrait**, so only 6.9" iPhone screenshots are
needed. iPad can be added in a later version.

Store images (made from the demo data) are in the project files under
`squareup-store/`: `iphone-6.9/` (1320×2868), `android-phone/` (1080×1920),
`play-feature-graphic.png` (1024×500) and `play-icon-512.png`.

## 1. One-time setup (before either store)

1. **Pick a public support email** and add it as a repository variable:
   GitHub › Settings › Secrets and variables › Actions › Variables ›
   `SUPPORT_EMAIL`. It is shown on the website and in the store listings.
2. **Publish the website** (free Cloudflare Pages):
   - Sign up at <https://dash.cloudflare.com/sign-up> (free).
   - Copy your **Account ID** (Workers & Pages overview, right-hand side).
   - My Profile › API Tokens › Create Token › "Edit Cloudflare Workers"
     template is fine, or a custom token with **Account › Cloudflare Pages ›
     Edit**.
   - Add GitHub secrets `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_API_TOKEN`.
   - Actions › Deploy website › Run workflow. The pages appear at
     <https://squareup-split.pages.dev> (if that name is taken, Cloudflare picks a
     similar one; tell Claude so the app links can be updated).
3. **Create the review account** in Supabase: Authentication › Users › Add
   user › Create new user. Email `review@squareup.app` (any address works,
   no email is sent), a strong password, tick **Auto Confirm User**. Make sure
   Authentication › Sign In / Providers › Email is enabled.
4. **Give it some data:** on your iPhone (TestFlight), sign out, use "Sign in
   with a password" with the review account, create a group or two and add a
   few expenses, so reviewers see a working app. Then sign back in as
   yourself.

## 2. App Store Connect (iPhone)

App Store Connect › squareUp Split › Distribution › iOS App 1.0.

**App Information**
- Subtitle: `Split bills with friends`
- Category: Finance (secondary: Travel)
- Content rights: "Yes, it contains, shows or accesses third-party content"
  and you have the rights (group cover photos are Unsplash-licensed).
- Age rating: answer "None" / "No" to everything → 4+.

**Pricing and Availability:** Free, all countries.

**App Privacy** (Get Started › "Yes, we collect data"). For every type below
choose: purpose **App Functionality**, **linked to the user**, **not used for
tracking**.
- Contact Info: Name, Email Address, Phone Number
- User Content: Photos or Videos, Other User Content
- Identifiers: User ID
- Financial Info: Payment Info (optional bank account number and sort code
  under Profile › Get paid), Other Financial Info (the expenses people record,
  Monzo / Revolut / PayPal usernames)

Privacy Policy URL: `https://squareup-split.pages.dev/privacy`

**Version 1.0**
- Screenshots: upload the six files from `squareup-store/iphone-6.9/` to the
  6.9" display slot.
- Promotional text: `Free and ad-free. Track shared costs in any currency and
  settle up with the fewest payments.`
- Description:

  > squareUp is the free, simple way to split costs with friends, housemates
  > and travel buddies. No ads, no paid plan, no limits.
  >
  > • Add an expense in seconds and split it equally, by percentage, by exact
  >   amounts, or item by item from the bill
  > • Groups for trips, house bills, sports and nights out
  > • Expenses in any currency; balances shown in yours
  > • The fewest payments to settle everyone up
  > • Receipt photos, notes, search and spending charts
  > • Add friends who aren't on squareUp yet
  > • Dark mode and Face ID lock
  >
  > Your groups are private: only the people in a group can see its expenses.

- Keywords: `split,bills,expenses,group,trip,roommates,share,costs,iou,settle,travel,friends`
- Support URL: `https://squareup-split.pages.dev/support`
- Marketing URL: `https://squareup-split.pages.dev`
- Copyright: `2026 <your name>`
- Build: the newest TestFlight build from this PR or later (it has the
  password sign-in).
- App Review Information: sign-in required ✓, username and password of the
  review account. Notes:

  > Sign in: on the first screen tap "Sign in with a password" and use the
  > account above. Sign in with Apple also works.
  > Account deletion: Profile › Delete account.
  > squareUp records shared expenses; it does not move money or process
  > payments.

- Then **Add for Review** › **Submit to App Review**.

## 3. Google Play Console (Android)

Your account is a new personal account, so Google requires a **closed test
with at least 12 testers opted in for 14 days in a row** before it unlocks
Production. Start this as early as possible; everything below can be filled
in while it runs.

**Store listing** (Grow › Store presence › Main store listing)
- App name: `squareUp: Split Bills` (30 characters max)
- Short description: `Split costs with friends. Free, simple, no ads.`
- Full description: same as the App Store one.
- App icon: `play-icon-512.png`; feature graphic: `play-feature-graphic.png`;
  phone screenshots: `squareup-store/android-phone/`.
- Category: Finance. Contact email: your support email. Website:
  `https://squareup-split.pages.dev`.

**App content** (Policy › App content)
- Privacy policy: `https://squareup-split.pages.dev/privacy`
- App access: "All or some functionality is restricted" › add the review
  account's email and password, with the note "Tap 'Sign in with a
  password' on the first screen."
- Ads: No ads.
- Content rating: category "Utility, productivity, communication or
  other", answer No to everything.
- Target audience: 18 and over (keeps the app out of the Families rules).
- Data safety:
  - Collects data: Yes. Shared with third parties: No. Encrypted in
    transit: Yes. Users can request deletion: Yes. Delete account URL:
    `https://squareup-split.pages.dev/delete-account`.
  - Personal info: Name, Email address, User IDs, Phone number. Financial
    info: User payment info (optional bank details under Get paid), Other
    financial info. Photos and videos: Photos. App activity:
    Other user-generated content. For each: collected, not shared,
    processing not ephemeral, optional except Email and User IDs (required),
    purpose **App functionality** and **Account management**.
- Financial features: "My app doesn't provide any financial features"
  (squareUp only records debts between friends; it moves no money).
- Government app: No. Health: none.

**Closed test:** Test and release › Testing › Closed testing › create a
track, upload the build (or promote the internal one), add at least 12
testers by email list or Google Group, roll out, and share the opt-in link.
After 14 days, Dashboard › Apply for production access.

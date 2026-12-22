# squareUp365.com

The squareUp365 website. The pages live in `../site/`; this folder holds the
small Node.js server that runs them on Hostinger (no dependencies, no build).

- **Phones** see a download card with the App Store and Google Play badges,
  and "or continue to the squareUp365 website" for the full site.
- **Computers** get the full site: the app's screens, a working settle-up
  calculator (same maths as the app), the feature list, questions and a QR
  code that sends a phone to the right store.
- Help, privacy, terms and delete-account pages, group invites (`/join/...`)
  and the app-link files (`/.well-known/...`) are served too, so this site can
  replace squareup-split.pages.dev whenever the app's links move over.

## Run it locally

```sh
cd website
npm start            # http://localhost:3000
npm test
```

## Deploy on Hostinger (Node.js web app)

The "Build squareUp365 website" GitHub workflow pushes a ready-to-run bundle
(server, `package.json` and a filled-in `public/` folder) to the branch
**`website-live`** on every change to `site/` or `website/`.

1. hPanel › Websites › Add website › **Node.js Apps** › Import Git repository,
   and pick `nmu1nmu-crypto/squareup`, branch **`website-live`**.
   (No Git access? Download `squareup365-website.zip` from the workflow run
   and choose "Upload your website files" instead.)
2. Build settings: framework **Other**, Node **22**, root directory **`/`**,
   entry file **`server.js`**. There is no build command.
3. Environment variables (all optional):
   - `CANONICAL_HOST=squareup365.com` sends www.squareup365.com there
   - `APP_STORE_URL`, `PLAY_URL` if the store links ever change
4. Point the domain at the app in hPanel and turn on SSL.

The server reads `PORT` from the environment, which Hostinger sets.

The public contact address, info@squareup365.com, is written into the pages
in `site/`. Change it there.

## What the server does

| Path | Serves |
| --- | --- |
| `/` | `index.html` (download card on phones, full site on computers) |
| `/privacy`, `/terms`, `/support`, `/delete-account` | the pages, without `.html` (old `.html` links redirect) |
| `/join/<token>` | `join.html`, the group invite page |
| `/.well-known/*` | iOS and Android app-link files, as JSON |
| `/get` | 302 to the App Store on iPhone, Google Play on Android, else home (the QR code) |
| anything else | `404.html` |

Text files are gzipped, HTML is `no-cache`, images and fonts are cached for a
week, and every response carries security headers and a content security policy.

## Design notes

Built with the Hallmark design rules (github.com/Nutlope/hallmark): the brand's
own colours from the app (deep emerald `#064E3B`, app green `#3F987C`, mint
`#6EE7B7`), Rethink Sans for headings, Figtree for text and Inter 800 only for
the squareUp365 wordmark (all SIL Open Font License, self-hosted in
`site/fonts/`). The decisions are recorded at the top of `site/site.css`.
Screenshots in `site/img/screen-*.webp` are cut from the store images in the
project files; replace them with the same names to update the site.

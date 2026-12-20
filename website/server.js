// squareUp365.com web server.
//
// A small static server with no dependencies, made for Hostinger's Node.js
// hosting (or any host that runs `npm start`). It serves the pages in
// ../site (or ./public in a deploy bundle) with clean URLs, the group invite
// page, the app-link files phones read, and /get, which sends a phone
// straight to its app store.
//
// Settings, all optional, from environment variables:
//   PORT                       port to listen on (default 3000)
//   CANONICAL_HOST             e.g. squareup365.com: other hosts (www.) are
//                              redirected there
//   SUPPORT_EMAIL              public contact address on the pages
//   APPLE_TEAM_ID              iOS universal links for /join/*
//   ANDROID_SHA256_LIST        Android app links, a JSON list of SHA-256
//                              fingerprints, e.g. ["AB:CD:..."]
//   SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY  the invite page shows the group
//   APP_STORE_URL              App Store listing (default: squareUp's listing)
//   PLAY_URL                   Google Play listing (default: squareUp's listing)
// A placeholder left empty here keeps whatever the deploy bundle already
// filled in, so the same server works with a bundle built by GitHub Actions.

import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { existsSync } from "node:fs";
import { extname, join, normalize, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { gzipSync } from "node:zlib";

const here = fileURLToPath(new URL(".", import.meta.url));
const root = resolve(
  process.env.PUBLIC_DIR ||
    (existsSync(join(here, "public")) ? join(here, "public") : join(here, "..", "site")),
);

export const APP_STORE_URL = process.env.APP_STORE_URL || "https://apps.apple.com/app/id6848791455";
export const PLAY_URL =
  process.env.PLAY_URL || "https://play.google.com/store/apps/details?id=app.squareup.split";

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".webp": "image/webp",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
  ".txt": "text/plain; charset=utf-8",
  ".xml": "application/xml; charset=utf-8",
};
const TEXT = new Set([".html", ".css", ".js", ".json", ".svg", ".txt", ".xml", ""]);

// Placeholders the pages carry until they are published.
function substitutions() {
  const env = process.env;
  const subs = {};
  if (env.SUPPORT_EMAIL) subs["{{SUPPORT_EMAIL}}"] = env.SUPPORT_EMAIL;
  if (env.APPLE_TEAM_ID) subs["__APPLE_TEAM_ID__"] = env.APPLE_TEAM_ID;
  if (env.ANDROID_SHA256_LIST) subs["__ANDROID_SHA256_LIST__"] = env.ANDROID_SHA256_LIST;
  if (env.SUPABASE_URL) subs["__SUPABASE_URL__"] = env.SUPABASE_URL;
  if (env.SUPABASE_PUBLISHABLE_KEY) subs["__SUPABASE_PUBLISHABLE_KEY__"] = env.SUPABASE_PUBLISHABLE_KEY;
  subs["__APP_STORE_URL__"] = APP_STORE_URL;
  // An app-links file that was never filled would be invalid JSON.
  subs["__ANDROID_SHA256_LIST__"] ??= "[]";
  return subs;
}
const SUBS = substitutions();

const cache = new Map();

async function load(file) {
  const hit = cache.get(file);
  if (hit) return hit;
  let body = await readFile(file);
  const ext = extname(file);
  if (TEXT.has(ext)) {
    let text = body.toString("utf8");
    for (const [k, v] of Object.entries(SUBS)) text = text.split(k).join(v);
    body = Buffer.from(text);
  }
  const entry = {
    body,
    gz: TEXT.has(ext) && body.length > 1024 ? gzipSync(body) : null,
    type: file.includes(`${sep}.well-known${sep}`) ? TYPES[".json"] : TYPES[ext] || "application/octet-stream",
    ext,
  };
  cache.set(file, entry);
  return entry;
}

async function isFile(p) {
  try {
    return (await stat(p)).isFile();
  } catch {
    return false;
  }
}

// Maps a URL path to a file in the site, or null.
export async function resolvePath(pathname) {
  if (/^\/join\/[A-Za-z0-9_-]{1,64}\/?$/.test(pathname) || pathname === "/join") {
    return join(root, "join.html");
  }
  let decoded;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return null;
  }
  if (decoded.includes("\0")) return null;
  const clean = normalize(decoded).replace(/^(\.\.[/\\])+/, "");
  const base = join(root, clean);
  if (base !== root && !base.startsWith(root + sep)) return null;
  // Never serve the deploy helpers.
  if (/(^|[/\\])(fill-app-links\.sh|_headers|_redirects)$/.test(clean)) return null;
  const candidates = clean.endsWith("/")
    ? [join(base, "index.html")]
    : [base, base + ".html", join(base, "index.html")];
  for (const c of candidates) if (await isFile(c)) return c;
  return null;
}

// /get: the QR code on the website. Phones go to their store, others home.
export function storeFor(userAgent = "") {
  if (/iPhone|iPad|iPod/i.test(userAgent)) return APP_STORE_URL;
  if (/Android/i.test(userAgent)) return PLAY_URL;
  return "/";
}

const SECURITY = {
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "X-Frame-Options": "DENY",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
  "Strict-Transport-Security": "max-age=31536000",
};

export async function handle(req, res) {
  const headers = { ...SECURITY };
  const url = new URL(req.url, "http://localhost");
  const host = (req.headers["x-forwarded-host"] || req.headers.host || "").split(":")[0];
  const canonical = process.env.CANONICAL_HOST;

  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { ...headers, Allow: "GET, HEAD" });
    return res.end();
  }
  if (canonical && host && host !== canonical && host !== "localhost" && !host.startsWith("127.")) {
    res.writeHead(301, { ...headers, Location: `https://${canonical}${url.pathname}${url.search}` });
    return res.end();
  }
  if (url.pathname === "/get") {
    res.writeHead(302, { ...headers, Location: storeFor(req.headers["user-agent"]), "Cache-Control": "no-store" });
    return res.end();
  }
  // /privacy.html and /privacy/ both become /privacy.
  const m = url.pathname.match(/^(.+?)(?:\.html|\/)$/);
  if (m && m[1] !== "" && !url.pathname.startsWith("/join") && url.pathname !== "/index.html") {
    const target = m[1] === "/index" ? "/" : m[1];
    if (await resolvePath(target)) {
      res.writeHead(301, { ...headers, Location: target + url.search });
      return res.end();
    }
  }
  if (url.pathname === "/index.html") {
    res.writeHead(301, { ...headers, Location: "/" });
    return res.end();
  }

  let file = await resolvePath(url.pathname);
  let status = 200;
  if (!file) {
    file = join(root, "404.html");
    status = 404;
  }
  let entry;
  try {
    entry = await load(file);
  } catch {
    res.writeHead(404, { ...headers, "Content-Type": TYPES[".txt"] });
    return res.end("Not found");
  }

  headers["Content-Type"] = entry.type;
  headers["Cache-Control"] =
    entry.ext === ".html" || file.includes(`${sep}.well-known${sep}`)
      ? "no-cache"
      : "public, max-age=604800";
  if (entry.ext === ".html") {
    headers["Content-Security-Policy"] =
      "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self' 'unsafe-inline'; " +
      "connect-src 'self' https://*.supabase.co; font-src 'self'; frame-ancestors 'none'; base-uri 'self'";
  }
  if (url.pathname.startsWith("/join")) headers["X-Robots-Tag"] = "noindex";

  let body = entry.body;
  if (entry.gz && /\bgzip\b/.test(req.headers["accept-encoding"] || "")) {
    body = entry.gz;
    headers["Content-Encoding"] = "gzip";
    headers["Vary"] = "Accept-Encoding";
  }
  headers["Content-Length"] = body.length;
  res.writeHead(status, headers);
  res.end(req.method === "HEAD" ? undefined : body);
}

// Start listening unless the tests imported this file. Hostinger starts the
// app through its own loader (so process.argv[1] isn't this file) and may
// pass PORT as a socket path rather than a number.
if (!process.env.NODE_TEST_CONTEXT) {
  const port = process.env.PORT || 3000;
  createServer((req, res) => {
    handle(req, res).catch((err) => {
      console.error(err);
      if (!res.headersSent) res.writeHead(500, { "Content-Type": TYPES[".txt"] });
      res.end("Something went wrong");
    });
  }).listen(port, () => console.log(`squareUp365 website on port ${port}, serving ${root}`));
}

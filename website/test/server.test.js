import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";

process.env.SUPPORT_EMAIL = "help@example.com";
const { handle, storeFor } = await import("../server.js");

let server;
let base;
before(async () => {
  server = createServer((req, res) => handle(req, res));
  await new Promise((r) => server.listen(0, r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());

const get = (path, headers = {}) => fetch(base + path, { redirect: "manual", headers });

test("home page is served with the support email filled in", async () => {
  const res = await get("/");
  assert.equal(res.status, 200);
  const html = await res.text();
  assert.match(html, /squared up for free/);
  assert.match(html, /help@example\.com/);
  assert.doesNotMatch(html, /\{\{SUPPORT_EMAIL\}\}/);
});

test("clean URLs, and .html redirects to them", async () => {
  assert.equal((await get("/privacy")).status, 200);
  const res = await get("/privacy.html");
  assert.equal(res.status, 301);
  assert.equal(res.headers.get("location"), "/privacy");
});

test("invite links serve the join page", async () => {
  const res = await get("/join/AbC123_x");
  assert.equal(res.status, 200);
  assert.match(await res.text(), /Join a group on squareUp/);
});

test("app-link files are JSON", async () => {
  const res = await get("/.well-known/assetlinks.json");
  assert.equal(res.status, 200);
  assert.match(res.headers.get("content-type"), /application\/json/);
  JSON.parse(await res.text());
});

test("deploy helpers and paths outside the site are not served", async () => {
  assert.equal((await get("/fill-app-links.sh")).status, 404);
  assert.equal((await get("/..%2fwebsite%2fserver.js")).status, 404);
  assert.equal((await get("/nope")).status, 404);
});

test("/get sends phones to their store", async () => {
  assert.match(storeFor("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0)"), /apps\.apple\.com/);
  assert.match(storeFor("Mozilla/5.0 (Linux; Android 15)"), /play\.google\.com/);
  assert.equal(storeFor("Mozilla/5.0 (Macintosh)"), "/");
  const res = await get("/get", { "user-agent": "Android" });
  assert.equal(res.status, 302);
});

test("only GET and HEAD", async () => {
  const res = await fetch(base + "/", { method: "POST" });
  assert.equal(res.status, 405);
});

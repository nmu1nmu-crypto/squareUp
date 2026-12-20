// The browser app at /app/, served from a pretend deploy bundle.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = mkdtempSync(join(tmpdir(), "sq-public-"));
mkdirSync(join(dir, "app", "canvaskit"), { recursive: true });
writeFileSync(join(dir, "index.html"), "<h1>home</h1>");
writeFileSync(join(dir, "404.html"), "<h1>missing</h1>");
writeFileSync(join(dir, "app", "index.html"), '<base href="/app/"><p>{{SUPPORT_EMAIL}}</p>');
writeFileSync(join(dir, "app", "main.dart.js"), "x".repeat(5000));
writeFileSync(join(dir, "app", "canvaskit", "canvaskit.wasm"), Buffer.alloc(4096, 1));
process.env.PUBLIC_DIR = dir;
process.env.SUPPORT_EMAIL = "test@example.com";

const { handle } = await import("../server.js");

let server;
let base;
before(async () => {
  server = createServer((req, res) => handle(req, res));
  await new Promise((r) => server.listen(0, r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());

const get = (path, headers = {}) => fetch(base + path, { redirect: "manual", headers });

test("/app redirects to /app/, which serves the app", async () => {
  const r = await get("/app");
  assert.equal(r.status, 301);
  assert.equal(r.headers.get("location"), "/app/");
  const res = await get("/app/");
  assert.equal(res.status, 200);
  assert.match(res.headers.get("content-security-policy"), /wasm-unsafe-eval/);
  assert.equal(res.headers.get("x-robots-tag"), "noindex");
  // The app's files are left exactly as built.
  assert.match(await res.text(), /\{\{SUPPORT_EMAIL\}\}/);
  assert.equal((await get("/app/index.html")).status, 200);
});

test("app files are always re-checked, with ETags", async () => {
  const res = await get("/app/main.dart.js");
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("cache-control"), "no-cache");
  const etag = res.headers.get("etag");
  assert.ok(etag);
  const again = await get("/app/main.dart.js", { "if-none-match": etag });
  assert.equal(again.status, 304);
});

test("the engine is served as compressed WebAssembly", async () => {
  const res = await get("/app/canvaskit/canvaskit.wasm", { "accept-encoding": "gzip" });
  assert.equal(res.status, 200);
  assert.equal(res.headers.get("content-type"), "application/wasm");
  assert.equal(res.headers.get("content-encoding"), "gzip");
});

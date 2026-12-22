import { assertEquals } from "jsr:@std/assert@1";
import { clientSecret, revokeApple } from "./apple.ts";

const b64 = (s: string) => btoa(s).replace(/=+$/, "");
const idToken = (sub: string) => `h.${b64(JSON.stringify({ sub }))}.s`;

const pair = await crypto.subtle.generateKey(
  { name: "ECDSA", namedCurve: "P-256" },
  true,
  ["sign", "verify"],
);
const der = new Uint8Array(
  await crypto.subtle.exportKey("pkcs8", pair.privateKey),
);
const pem = `-----BEGIN PRIVATE KEY-----\n${
  btoa(String.fromCharCode(...der)).replace(/(.{64})/g, "$1\n")
}\n-----END PRIVATE KEY-----\n`;
const key = {
  teamId: "TEAM",
  keyId: "KEY",
  privateKey: pem,
  clientId: "app.squareup.split",
};

/** A pretend Apple, recording what it was asked. */
function apple(token: Response, revoke = new Response(null)) {
  const calls: { path: string; form: Record<string, string> }[] = [];
  const send = (url: string, init: RequestInit) => {
    const path = new URL(url).pathname;
    calls.push({
      path,
      form: Object.fromEntries(new URLSearchParams(init.body as string)),
    });
    return Promise.resolve(path === "/auth/token" ? token : revoke);
  };
  return { calls, send };
}

Deno.test("the client secret is signed for Apple with our key", async () => {
  const now = Date.UTC(2026, 11, 22);
  for (const privateKey of [pem, pem.replaceAll("\n", "\\n")]) {
    const jwt = await clientSecret({ ...key, privateKey }, now);
    const [h, p, s] = jwt.split(".");
    const text = (x: string) => atob(x.replace(/-/g, "+").replace(/_/g, "/"));
    assertEquals(JSON.parse(text(h)), { alg: "ES256", kid: "KEY" });
    assertEquals(JSON.parse(text(p)), {
      iss: "TEAM",
      iat: now / 1000,
      exp: now / 1000 + 300,
      aud: "https://appleid.apple.com",
      sub: "app.squareup.split",
    });
    assertEquals(
      await crypto.subtle.verify(
        { name: "ECDSA", hash: "SHA-256" },
        pair.publicKey,
        Uint8Array.from(text(s), (c) => c.charCodeAt(0)),
        new TextEncoder().encode(`${h}.${p}`),
      ),
      true,
    );
  }
});

Deno.test("the code is swapped for a token, which is revoked", async () => {
  const a = apple(
    Response.json({ refresh_token: "rt", id_token: idToken("me") }),
  );
  assertEquals(await revokeApple(key, "c0de", "me", a.send), { revoked: true });
  assertEquals(a.calls.map((c) => c.path), ["/auth/token", "/auth/revoke"]);
  assertEquals(a.calls[0].form.code, "c0de");
  assertEquals(a.calls[0].form.grant_type, "authorization_code");
  assertEquals(a.calls[1].form.token, "rt");
  assertEquals(a.calls[1].form.token_type_hint, "refresh_token");
  assertEquals(a.calls[1].form.client_id, "app.squareup.split");
});

Deno.test("someone else's Apple Account is left alone", async () => {
  const a = apple(
    Response.json({ refresh_token: "rt", id_token: idToken("other") }),
  );
  const r = await revokeApple(key, "c0de", "me", a.send);
  assertEquals(r, { revoked: false, reason: "different Apple Account" });
  assertEquals(a.calls.length, 1);
});

Deno.test("Apple's refusals are reported", async () => {
  const bad = apple(Response.json({ error: "invalid_grant" }, { status: 400 }));
  assertEquals(await revokeApple(key, "old", "me", bad.send), {
    revoked: false,
    reason: "token: invalid_grant",
  });
  const down = apple(
    Response.json({ refresh_token: "rt", id_token: idToken("me") }),
    new Response("oops", { status: 503 }),
  );
  assertEquals(await revokeApple(key, "c0de", "me", down.send), {
    revoked: false,
    reason: "revoke: 503",
  });
});

// Talks to Apple's Sign in with Apple server. Kept apart from index.ts so
// it can be tested without starting the server or calling Apple.

const APPLE = "https://appleid.apple.com";

export type AppleKey = {
  teamId: string;
  keyId: string;
  /** The whole .p8 file; the BEGIN/END lines are optional. */
  privateKey: string;
  /** The app's bundle id: codes from the native iPhone sheet belong to it. */
  clientId: string;
};

export type RevokeResult = { revoked: true } | {
  revoked: false;
  reason: string;
};

type Fetch = (url: string, init: RequestInit) => Promise<Response>;

/** The short-lived signed token Apple accepts as our client secret. */
export async function clientSecret(k: AppleKey, now = Date.now()) {
  const der = k.privateKey
    .replace(/-----[^-]+-----/g, "")
    .replace(/\\n|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(der), (c) => c.charCodeAt(0)),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const iat = Math.floor(now / 1000);
  const body = [
    { alg: "ES256", kid: k.keyId },
    { iss: k.teamId, iat, exp: iat + 300, aud: APPLE, sub: k.clientId },
  ].map((part) => base64url(new TextEncoder().encode(JSON.stringify(part))))
    .join(".");
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(body),
  );
  return `${body}.${base64url(new Uint8Array(signature))}`;
}

/**
 * Swaps the one-time [code] from Apple's sheet for a refresh token and
 * revokes it, which removes squareUp365 from the person's Apple Account.
 * Nothing is revoked if the code is for a different Apple Account than
 * [appleUserId], the one linked to the squareUp365 account.
 */
export async function revokeApple(
  k: AppleKey,
  code: string,
  appleUserId: string,
  send: Fetch = fetch,
): Promise<RevokeResult> {
  const client = {
    client_id: k.clientId,
    client_secret: await clientSecret(k),
  };
  const post = (path: string, form: Record<string, string>) =>
    send(`${APPLE}${path}`, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ ...client, ...form }).toString(),
      signal: AbortSignal.timeout(10_000),
    });

  const res = await post("/auth/token", {
    grant_type: "authorization_code",
    code,
  });
  const tokens = await res.json().catch(() => ({}));
  if (!res.ok || !tokens.refresh_token) {
    return {
      revoked: false,
      reason: `token: ${tokens.error ?? res.status}`,
    };
  }
  // Straight from Apple over TLS, so its signature needs no checking.
  if (subject(tokens.id_token) !== appleUserId) {
    return { revoked: false, reason: "different Apple Account" };
  }

  const gone = await post("/auth/revoke", {
    token: tokens.refresh_token,
    token_type_hint: "refresh_token",
  });
  if (!gone.ok) {
    const e = await gone.json().catch(() => ({}));
    return { revoked: false, reason: `revoke: ${e.error ?? gone.status}` };
  }
  return { revoked: true };
}

function subject(idToken: unknown): string | null {
  try {
    const part = String(idToken).split(".")[1];
    return JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/"))).sub;
  } catch {
    return null;
  }
}

function base64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// Sends a push to everyone else in the group when something changes:
// an expense added, edited or deleted, a payment, or someone joining.
//
// Called by the queue_push() database trigger (pg_net) with
// {"activity_id": 123} and the shared secret in x-push-secret. It reads who
// to tell from public.push_targets() and sends each iPhone a notification
// straight through Apple (APNs, token auth), with the bell's unread count
// as the app icon badge. Android phones are skipped until FCM is set up.
//
// Secrets (Supabase > Edge Functions > Secrets):
//   PUSH_WEBHOOK_SECRET  optional; by default the Vault secret
//                        push_webhook_secret is read through the database
//   APNS_KEY_ID          10-character Key ID of the APNs key
//   APNS_TEAM_ID         10-character Apple team ID
//   APNS_PRIVATE_KEY     contents of the AuthKey_XXXXXXXXXX.p8 file
//   APNS_BUNDLE_ID       optional, defaults to app.squareup.split
//   APNS_SANDBOX         optional, "true" for Xcode debug builds
// See supabase/README.md "Push notifications".

import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

type Target = {
  token: string;
  platform: "ios" | "android";
  user_id: string;
  badge: number;
  kind: string;
  group_id: string;
  group_name: string;
  actor_name: string;
  other_name: string | null;
  summary: Record<string, unknown>;
};

Deno.serve(async (req) => {
  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const secret = await webhookSecret(db);
  if (!secret || req.headers.get("x-push-secret") !== secret) {
    return new Response("Forbidden", { status: 403 });
  }
  let activityId: number;
  try {
    activityId = Number((await req.json()).activity_id);
    if (!Number.isInteger(activityId)) throw new Error();
  } catch {
    return new Response("Expected {activity_id}", { status: 400 });
  }

  const { data, error } = await db.rpc("push_targets", {
    p_activity: activityId,
  });
  if (error) return new Response(error.message, { status: 500 });
  const targets = (data ?? []) as Target[];
  const ios = targets.filter((t) => t.platform === "ios");
  if (ios.length === 0) return Response.json({ sent: 0 });

  const apns = await apnsClient();
  if (!apns) {
    return new Response("APNs secrets are not set", { status: 503 });
  }

  const results = await Promise.all(ios.map(async (t) => {
    const res = await apns.send(t.token, payload(t));
    if (res.gone) await db.rpc("forget_push_device", { p_token: t.token });
    return res;
  }));
  const failed = results.filter((r) => !r.ok);
  for (const f of failed) console.error("APNs refused:", f.status, f.reason);
  return Response.json({
    sent: results.length - failed.length,
    failed: failed.length,
  });
});

/** The shared secret the trigger sends: from the env, else from Vault. */
let cachedSecret: string | undefined;
// deno-lint-ignore no-explicit-any
async function webhookSecret(db: SupabaseClient<any>) {
  const fromEnv = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (fromEnv) return fromEnv;
  if (cachedSecret) return cachedSecret;
  const { data } = await db.rpc("push_webhook_secret") as { data: unknown };
  if (typeof data === "string" && data.length >= 16) cachedSecret = data;
  return cachedSecret;
}

/** The notification: group name as the title, "Sam added Balls (£12.50)". */
export function payload(t: Target) {
  return {
    aps: {
      alert: { title: t.group_name, body: message(t) },
      badge: t.badge,
      sound: "default",
      "thread-id": t.group_id,
    },
    group_id: t.group_id,
    kind: t.kind,
  };
}

/** Same wording as AppNotification.message in the app. */
export function message(
  t: Pick<Target, "kind" | "actor_name" | "other_name" | "summary">,
) {
  const s = t.summary ?? {};
  const desc = typeof s.description === "string" && s.description.trim()
    ? s.description
    : "an expense";
  const cost =
    typeof s.amount_minor === "number" && typeof s.currency === "string"
      ? ` (${formatMoney(s.amount_minor, s.currency)})`
      : "";
  const who = t.actor_name;
  switch (t.kind) {
    case "expense_added":
      return `${who} added ${desc}${cost}`;
    case "expense_updated":
      return `${who} edited ${desc}${cost}`;
    case "expense_deleted":
      return `${who} deleted ${desc}${cost}`;
    case "expense_restored":
      return `${who} restored ${desc}${cost}`;
    case "payment_added":
      return `${who} recorded a payment to ${t.other_name ?? "someone"}${cost}`;
    case "payment_deleted":
      return `${who} removed a payment${cost}`;
    case "member_joined":
    case "placeholder_claimed":
      return `${who} joined the group`;
    default:
      return `${who} made a change`;
  }
}

export function formatMoney(minor: number, currency: string) {
  const fmt = new Intl.NumberFormat("en-GB", {
    style: "currency",
    currency,
    currencyDisplay: "narrowSymbol",
  });
  const digits = fmt.resolvedOptions().maximumFractionDigits ?? 2;
  return fmt.format(minor / 10 ** digits);
}

// ------------------------------------------------------------------ APNs

type SendResult = {
  ok: boolean;
  gone: boolean;
  status: number;
  reason?: string;
};

async function apnsClient() {
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const pem = Deno.env.get("APNS_PRIVATE_KEY");
  if (!keyId || !teamId || !pem) return null;
  const topic = Deno.env.get("APNS_BUNDLE_ID") ?? "app.squareup.split";
  const host = Deno.env.get("APNS_SANDBOX") === "true"
    ? "https://api.sandbox.push.apple.com"
    : "https://api.push.apple.com";
  const jwt = await apnsToken(keyId, teamId, pem);

  return {
    async send(token: string, body: unknown): Promise<SendResult> {
      const res = await fetch(`${host}/3/device/${token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": topic,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        },
        body: JSON.stringify(body),
      });
      if (res.ok) {
        await res.body?.cancel();
        return { ok: true, gone: false, status: res.status };
      }
      const reason = (await res.json().catch(() => ({}))).reason as
        | string
        | undefined;
      // The app was deleted or the token belongs to another build.
      const gone = res.status === 410 ||
        reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic";
      return { ok: false, gone, status: res.status, reason };
    },
  };
}

/** Provider token for APNs: an ES256 JWT signed with the .p8 key. */
export async function apnsToken(keyId: string, teamId: string, pem: string) {
  const der = Uint8Array.from(
    atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "")),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const enc = (o: unknown) =>
    b64url(new TextEncoder().encode(JSON.stringify(o)));
  const unsigned = `${enc({ alg: "ES256", kid: keyId })}.${
    enc({ iss: teamId, iat: Math.floor(Date.now() / 1000) })
  }`;
  const sig = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${b64url(new Uint8Array(sig))}`;
}

function b64url(bytes: Uint8Array) {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

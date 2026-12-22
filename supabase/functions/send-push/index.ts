// Sends a push to everyone else in the group when something changes:
// an expense added, edited or deleted, a payment, or someone joining.
// Also sends settle-up breakdowns ({"settlement_id"}) and end-of-trip
// settle reminders ({"reminders": true}) by push and email, and passes
// reports from the app's Report button ({"report_id"}) to support by email.
//
// Called by the queue_push() database trigger (pg_net) with
// {"activity_id": 123} and the shared secret in x-push-secret. It reads who
// to tell from public.push_targets() and sends each iPhone a notification
// straight through Apple (APNs, token auth), with the bell's unread count
// as the app icon badge, and each Android phone one through Firebase Cloud
// Messaging (FCM HTTP v1). A platform whose secrets aren't set is skipped.
//
// Secrets (Supabase > Edge Functions > Secrets):
//   PUSH_WEBHOOK_SECRET  optional; by default the Vault secret
//                        push_webhook_secret is read through the database
//   APNS_KEY_ID          10-character Key ID of the APNs key
//   APNS_TEAM_ID         10-character Apple team ID
//   APNS_PRIVATE_KEY     contents of the AuthKey_XXXXXXXXXX.p8 file
//   APNS_BUNDLE_ID       optional, defaults to app.squareup.split
//   APNS_SANDBOX         optional, "true" for Xcode debug builds
//   FCM_SERVICE_ACCOUNT_JSON  the whole service account key file from
//                        Firebase > Project settings > Service accounts
//                        (for Android phones)
//   RESEND_API_KEY       optional, for emails (resend.com)
//   EMAIL_FROM           optional, e.g. "squareUp365 <hello@your-domain>"
//   REPORTS_EMAIL        optional, who gets reports; defaults to
//                        info@squareup365.com
// See supabase/README.md "Push notifications".

import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  type Notice,
  reminderNotice,
  type ReminderRow,
  type SettleDetails,
  settlementNotice,
} from "./notices.ts";
import { apnsPayload, fcmMessage, type Push } from "./push.ts";
import { type Report, reportEmail } from "./report.ts";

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
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return new Response("Expected JSON", { status: 400 });
  }
  if (typeof body.settlement_id === "string") {
    return Response.json(await sendSettlement(db, body.settlement_id));
  }
  if (typeof body.report_id === "string") {
    return Response.json(await sendReport(db, body.report_id));
  }
  if (body.reminders === true) {
    return Response.json(await sendReminders(db));
  }
  const activityId = Number(body.activity_id);
  if (!Number.isInteger(activityId)) {
    return new Response("Expected {activity_id}", { status: 400 });
  }

  const { data, error } = await db.rpc("push_targets", {
    p_activity: activityId,
  });
  if (error) return new Response(error.message, { status: 500 });
  const targets = (data ?? []) as Target[];
  if (targets.length === 0) return Response.json({ sent: 0 });

  const phones = await pushClients();
  const results = await Promise.all(targets.map((t) =>
    sendPush(db, phones, t, {
      title: t.group_name,
      body: message(t),
      badge: t.badge,
      groupId: t.group_id,
      kind: t.kind,
    })
  ));
  const sent = results.filter((r) => r === true).length;
  const failed = results.filter((r) => r === false).length;
  return Response.json({
    sent,
    failed,
    skipped: results.length - sent - failed,
  });
});

// ------------------------------------------------------------- phones

type PushClients = {
  apns: Awaited<ReturnType<typeof apnsClient>>;
  fcm: Awaited<ReturnType<typeof fcmClient>>;
};

async function pushClients(): Promise<PushClients> {
  const [apns, fcm] = await Promise.all([
    apnsClient(),
    fcmClient().catch((e) => {
      console.error("FCM not usable:", e);
      return null;
    }),
  ]);
  return { apns, fcm };
}

/**
 * Sends one notification to one phone. true = delivered to Apple/Google,
 * false = refused, null = that platform isn't set up (skipped). Phones
 * that are gone (app deleted) are forgotten.
 */
async function sendPush(
  // deno-lint-ignore no-explicit-any
  db: SupabaseClient<any>,
  c: PushClients,
  d: { token: string; platform: string },
  p: Push,
): Promise<boolean | null> {
  let res: SendResult;
  if (d.platform === "ios" && c.apns) {
    res = await c.apns.send(d.token, apnsPayload(p));
  } else if (d.platform === "android" && c.fcm) {
    res = await c.fcm.send(d.token, p);
  } else {
    return null;
  }
  if (res.gone) await db.rpc("forget_push_device", { p_token: d.token });
  if (!res.ok) {
    console.error(d.platform, "push refused:", res.status, res.reason);
  }
  return res.ok;
}

// ------------------------------------------------- settle-ups and reminders

type Person = {
  user_id: string;
  email: string | null;
  wants_push: boolean;
  wants_email: boolean;
  badge: number;
};

type Device = { user_id: string; token: string; platform: string };

/** Every phone (iPhone and Android) of these people. */
async function devicesFor(
  // deno-lint-ignore no-explicit-any
  db: SupabaseClient<any>,
  users: string[],
): Promise<Device[]> {
  if (users.length === 0) return [];
  const { data, error } = await db.rpc("push_devices_for", {
    p_users: users,
  });
  if (error) console.error("push_devices_for:", error.message);
  return (data ?? []) as Device[];
}

/** Sends one notice to one person: their phones and email. */
async function deliver(
  // deno-lint-ignore no-explicit-any
  db: SupabaseClient<any>,
  phones: PushClients,
  devices: Device[],
  p: Person,
  n: Notice,
  kind: string,
) {
  let pushed = 0;
  let emailed = false;
  if (p.wants_push) {
    for (const d of devices.filter((d) => d.user_id === p.user_id)) {
      const ok = await sendPush(db, phones, d, {
        title: n.title,
        body: n.body,
        badge: p.badge,
        groupId: n.groupId ?? null,
        kind,
      });
      if (ok) pushed++;
    }
  }
  if (p.wants_email && p.email) {
    emailed = await sendEmail(p.email, n);
  }
  return { pushed, emailed };
}

// deno-lint-ignore no-explicit-any
async function sendSettlement(db: SupabaseClient<any>, id: string) {
  const { data: s, error } = await db.from("settlements")
    .select("details, notified_at").eq("id", id).single();
  if (error || !s) return { error: error?.message ?? "not found" };
  if (s.notified_at) return { skipped: "already sent" };
  const { data: people } = await db.rpc("settlement_targets", {
    p_settlement: id,
  });
  const phones = await pushClients();
  const list = (people ?? []) as Person[];
  const devices = await devicesFor(db, list.map((p) => p.user_id));
  let pushed = 0;
  let emailed = 0;
  for (const p of list) {
    const n = settlementNotice(s.details as SettleDetails, p.user_id);
    const r = await deliver(db, phones, devices, p, n, "settlement");
    pushed += r.pushed;
    if (r.emailed) emailed++;
  }
  await db.from("settlements").update({ notified_at: new Date().toISOString() })
    .eq("id", id);
  return { pushed, emailed };
}

// deno-lint-ignore no-explicit-any
async function sendReminders(db: SupabaseClient<any>) {
  const { data: due, error } = await db.rpc("due_settle_reminders");
  if (error) return { error: error.message };
  const byGroup = new Map<string, string[]>();
  for (const d of (due ?? []) as { group_id: string; user_id: string }[]) {
    byGroup.set(d.group_id, [...(byGroup.get(d.group_id) ?? []), d.user_id]);
  }
  const phones = await pushClients();
  const devices = await devicesFor(
    db,
    [...new Set([...byGroup.values()].flat())],
  );
  let pushed = 0;
  let emailed = 0;
  for (const [groupId, users] of byGroup) {
    const { data: g } = await db.from("groups").select("name, end_date")
      .eq("id", groupId).single();
    const { data: rows } = await db.rpc("settle_reminder_group", {
      p_group: groupId,
    });
    for (const userId of users) {
      // Marked first, so a failure never sends the same reminder twice.
      const { error: dup } = await db.from("settle_reminders")
        .insert({ group_id: groupId, user_id: userId });
      if (dup) continue;
      const row = ((rows ?? []) as (ReminderRow & {
        email: string | null;
        wants_email: boolean;
        badge: number;
      })[]).find((r) => r.user_id === userId);
      if (!g || !row) continue;
      const n = reminderNotice(
        groupId,
        g.name,
        g.end_date,
        rows as ReminderRow[],
        userId,
      );
      if (!n) continue;
      const r = await deliver(
        db,
        phones,
        devices,
        {
          user_id: userId,
          email: row.email,
          wants_push: true,
          wants_email: row.wants_email,
          badge: row.badge,
        },
        n,
        "settle_reminder",
      );
      pushed += r.pushed;
      if (r.emailed) emailed++;
    }
  }
  return { groups: byGroup.size, pushed, emailed };
}

/** Emails one report from the app's Report button to squareUp365 support. */
// deno-lint-ignore no-explicit-any
async function sendReport(db: SupabaseClient<any>, id: string) {
  const { data, error } = await db.from("content_reports")
    .select("*").eq("id", id).single();
  if (error || !data) return { error: error?.message ?? "not found" };
  if (data.emailed_at) return { skipped: "already sent" };
  const report = data as Report;
  let name: string | null = null;
  let email: string | null = null;
  if (report.reporter_id) {
    const [profile, account] = await Promise.all([
      db.from("profiles").select("display_name")
        .eq("id", report.reporter_id).maybeSingle(),
      db.auth.admin.getUserById(report.reporter_id),
    ]);
    name = profile.data?.display_name ?? null;
    email = account.data.user?.email ?? null;
  }
  const mail = reportEmail(report, { name, email });
  const to = Deno.env.get("REPORTS_EMAIL") || "info@squareup365.com";
  const emailed = await sendEmail(to, mail, mail.replyTo);
  if (emailed) {
    await db.from("content_reports")
      .update({ emailed_at: new Date().toISOString() }).eq("id", id);
  }
  return { emailed };
}

/**
 * Email through Resend (free tier: 3,000 a month). Needs the secrets
 * RESEND_API_KEY and EMAIL_FROM (e.g. "squareUp365 <hello@your-domain>", on a
 * domain verified in Resend). Without them, emails are skipped.
 */
async function sendEmail(
  to: string,
  n: Pick<Notice, "subject" | "text" | "html">,
  replyTo?: string | null,
) {
  const key = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!key || !from) return false;
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      authorization: `Bearer ${key}`,
      "content-type": "application/json",
    },
    body: JSON.stringify({
      from,
      to: [to],
      subject: n.subject,
      text: n.text,
      html: n.html,
      ...(replyTo ? { reply_to: replyTo } : {}),
    }),
  });
  if (!res.ok) {
    console.error("Email refused:", res.status, await res.text());
    return false;
  }
  await res.body?.cancel();
  return true;
}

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

/**
 * Firebase Cloud Messaging, HTTP v1. Needs the secret
 * FCM_SERVICE_ACCOUNT_JSON (the service account key file). Without it,
 * Android phones are skipped.
 */
async function fcmClient() {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
  if (!raw) return null;
  const sa = JSON.parse(raw) as {
    project_id: string;
    client_email: string;
    private_key: string;
  };
  const access = await googleAccessToken(sa.client_email, sa.private_key);
  const url =
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  return {
    async send(token: string, p: Push): Promise<SendResult> {
      const res = await fetch(url, {
        method: "POST",
        headers: {
          authorization: `Bearer ${access}`,
          "content-type": "application/json",
        },
        body: JSON.stringify(fcmMessage(token, p)),
      });
      if (res.ok) {
        await res.body?.cancel();
        return { ok: true, gone: false, status: res.status };
      }
      const err = (await res.json().catch(() => ({}))).error ?? {};
      const codes = ((err.details ?? []) as { errorCode?: string }[])
        .map((d) => d.errorCode);
      // The app was uninstalled or the token was replaced.
      const gone = res.status === 404 || codes.includes("UNREGISTERED");
      return {
        ok: false,
        gone,
        status: res.status,
        reason: codes.find(Boolean) ?? err.status ?? err.message,
      };
    },
  };
}

/** OAuth access token for a Google service account (RS256 JWT grant). */
async function googleAccessToken(email: string, pem: string) {
  const der = Uint8Array.from(
    atob(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "")),
    (c) => c.charCodeAt(0),
  );
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const enc = (o: unknown) =>
    b64url(new TextEncoder().encode(JSON.stringify(o)));
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${enc({ alg: "RS256", typ: "JWT" })}.${
    enc({
      iss: email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    })
  }`;
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${b64url(new Uint8Array(sig))}`,
    }),
  });
  if (!res.ok) {
    throw new Error(`Google token refused: ${res.status} ${await res.text()}`);
  }
  return (await res.json()).access_token as string;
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

// Turns forwarded booking emails into expenses.
//
// The inbound email service (Postmark) posts every email sent to
// <hash>+<token>@inbound.postmarkapp.com here as JSON. <token> says whose
// address it is and which group it belongs to. The email is read by
// parse.ts and handed to public.import_booking_email(), which adds the
// expense (or notes that it was a duplicate, unreadable, or Gmail's
// forwarding confirmation code).
//
// The webhook URL carries a shared secret: .../email-inbound?key=<secret>,
// checked against the Vault secret inbound_webhook_secret (or the
// INBOUND_WEBHOOK_SECRET env var). See supabase/README.md "Booking emails".
//
// It answers 200 for anything it has dealt with, even unreadable emails,
// so the service doesn't retry them; 500 only when the database failed.

import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { parseEmail } from "./parse.ts";

type Postmark = {
  From?: string;
  FromName?: string;
  FromFull?: { Email?: string; Name?: string };
  To?: string;
  Cc?: string;
  Bcc?: string;
  OriginalRecipient?: string;
  MailboxHash?: string;
  Subject?: string;
  Date?: string;
  MessageID?: string;
  TextBody?: string;
  HtmlBody?: string;
  Headers?: { Name: string; Value: string }[];
};

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });
  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const secret = await webhookSecret(db);
  const given = new URL(req.url).searchParams.get("key") ?? basicPassword(req);
  if (!secret || !given || !safeEqual(given, secret)) {
    return new Response("Forbidden", { status: 403 });
  }

  let mail: Postmark;
  try {
    mail = await req.json();
  } catch {
    return new Response("Expected JSON", { status: 400 });
  }

  const token = findToken(mail);
  if (!token) return Response.json({ status: "no_address" });

  const header = (name: string) =>
    mail.Headers?.find((h) => h.Name.toLowerCase() === name)?.Value;
  const sent = new Date(mail.Date ?? "");
  const parsed = parseEmail({
    fromName: mail.FromFull?.Name || mail.FromName || "",
    fromEmail: mail.FromFull?.Email || mail.From || "",
    subject: mail.Subject ?? "",
    text: mail.TextBody ?? "",
    html: mail.HtmlBody ?? "",
    date: isNaN(sent.getTime()) ? new Date() : sent,
    messageId: header("message-id") ?? mail.MessageID,
  });

  const { data, error } = await db.rpc("import_booking_email", {
    p_token: token,
    p_email: {
      ...parsed,
      from_name: mail.FromFull?.Name || mail.FromName || mail.From || null,
      subject: mail.Subject ?? null,
    },
  });
  if (error) {
    console.error("import_booking_email failed:", error.message);
    return new Response("Could not save", { status: 500 });
  }
  console.log("email", parsed.kind, "→", data);
  return Response.json(data);
});

/** The 10-letter token after the + in the address the email was sent to. */
export function findToken(m: Postmark): string | null {
  const hash = m.MailboxHash?.trim().toLowerCase();
  if (hash && /^[a-z0-9]{10}$/.test(hash)) return hash;
  for (const field of [m.OriginalRecipient, m.To, m.Cc, m.Bcc]) {
    const t = field?.match(/\+([a-z0-9]{10})@/i)?.[1];
    if (t) return t.toLowerCase();
  }
  return null;
}

function basicPassword(req: Request): string | null {
  const auth = req.headers.get("authorization");
  if (!auth?.startsWith("Basic ")) return null;
  try {
    return atob(auth.slice(6)).split(":").slice(1).join(":") || null;
  } catch {
    return null;
  }
}

function safeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

let cachedSecret: string | undefined;
// deno-lint-ignore no-explicit-any
async function webhookSecret(db: SupabaseClient<any>) {
  const fromEnv = Deno.env.get("INBOUND_WEBHOOK_SECRET");
  if (fromEnv) return fromEnv;
  if (cachedSecret) return cachedSecret;
  const { data } = await db.rpc("inbound_webhook_secret") as { data: unknown };
  if (typeof data === "string" && data.length >= 16) cachedSecret = data;
  return cachedSecret;
}

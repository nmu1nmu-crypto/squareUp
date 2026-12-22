// The email squareUp365 support gets when someone taps Report in the app.
// Pure function, so it can be tested without an email service
// (report_test.ts). Plain on purpose: it goes to us, not to a customer.

import { esc } from "./email_html.ts";
import { formatMoney } from "./notices.ts";

/** A row of public.content_reports. */
export type Report = {
  id: string;
  kind: "person" | "expense" | "group";
  reason: string;
  details: string | null;
  reporter_id: string | null;
  reported_user_id: string | null;
  group_id: string | null;
  target_id: string;
  snapshot: Record<string, unknown>;
  created_at: string;
};

export type Reporter = { name: string | null; email: string | null };

const REASONS: Record<string, string> = {
  harassment: "Harassment or bullying",
  offensive: "Offensive or inappropriate content",
  scam: "Scam or fraud",
  impersonation: "Pretending to be someone else",
  spam: "Spam",
  other: "Something else",
};

export function reportEmail(r: Report, by: Reporter) {
  const s = r.snapshot ?? {};
  const str = (k: string) =>
    typeof s[k] === "string" && (s[k] as string).trim()
      ? s[k] as string
      : null;
  const reason = REASONS[r.reason] ?? r.reason;
  const about = r.kind === "person"
    ? str("name")
    : r.kind === "expense"
    ? str("description")
    : str("group_name");
  const amount = typeof s.amount_minor === "number" &&
      typeof s.currency === "string"
    ? formatMoney(s.amount_minor, s.currency)
    : null;

  const rows: [string, string | null][] = [
    ["Reported", `${r.kind}: ${about ?? "unknown"}`],
    ["Reason", reason],
    ["What they said", r.details ?? "Nothing added"],
    ["Group", str("group_name")],
    ["Amount", amount],
    ["Added by", str("added_by")],
    ["Notes on it", str("notes")],
    [
      "Receipt photos",
      typeof s.receipts === "number" && s.receipts > 0
        ? String(s.receipts)
        : null,
    ],
    ["Cover photo", str("image_path")],
    [
      "Reported by",
      [by.name, by.email].filter(Boolean).join(", ") || "Account deleted",
    ],
    ["When", r.created_at],
    ["Reported account ID", r.reported_user_id],
    ["Group ID", r.group_id],
    [`${r.kind === "person" ? "Member" : "Item"} ID`, r.target_id],
    ["Report ID", r.id],
  ];
  const shown = rows.filter((x): x is [string, string] => x[1] !== null);
  const foot = by.email
    ? "Reply to this email to answer the person who reported it. " +
      "The person reported has not been told."
    : "The person reported has not been told.";

  return {
    // One line: names are typed by users.
    subject: `Report: ${reason} (${r.kind})`,
    text: shown.map(([k, v]) => `${k}: ${v}`).join("\n") + `\n\n${foot}`,
    html: `<!DOCTYPE html><html lang="en"><body style="font-family:sans-serif;font-size:15px;line-height:1.5">
<h2 style="font-size:19px">Someone reported ${
      r.kind === "expense" ? "an expense" : `a ${r.kind}`
    }</h2>
<table cellpadding="6" style="border-collapse:collapse">${
      shown.map(([k, v]) =>
        `<tr><td valign="top" style="color:#666">${
          esc(k)
        }</td><td valign="top" style="white-space:pre-wrap">${esc(v)}</td></tr>`
      ).join("")
    }</table>
<p>${esc(foot)}</p></body></html>`,
    replyTo: by.email,
  };
}

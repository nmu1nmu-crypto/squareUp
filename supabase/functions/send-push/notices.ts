// Wording for settle-up notices and end-of-trip reminders: the phone
// notification and the email. Pure functions, so they can be tested
// without Apple or an email service (notices_test.ts).

export type MoneyJson = { minor: number; currency: string; text?: string };
export type PersonJson = { name: string; user_id: string | null };

/** What the app saves with a settle-up (SettleNotice.toJson in the app). */
export type SettleDetails = {
  version?: number;
  from: PersonJson;
  to: PersonJson;
  amount: MoneyJson;
  method?: string | null;
  simplified?: boolean;
  across_groups?: boolean;
  legs?: {
    group_id: string;
    group_name: string;
    from: PersonJson;
    to: PersonJson;
    suggested: MoneyJson;
    recorded?: (MoneyJson & { from?: PersonJson; to?: PersonJson })[];
    how?: string[];
    plan?: string[];
  }[];
};

export type Notice = {
  title: string;
  body: string;
  subject: string;
  text: string;
  html: string;
  groupId: string | null;
};

const MAX_LINES = 40;

export function formatMoney(minor: number, currency: string) {
  try {
    const fmt = new Intl.NumberFormat("en-GB", {
      style: "currency",
      currency,
      currencyDisplay: "narrowSymbol",
    });
    const digits = fmt.resolvedOptions().maximumFractionDigits ?? 2;
    return fmt.format(minor / 10 ** digits);
  } catch {
    return `${(minor / 100).toFixed(2)} ${currency}`;
  }
}

const money = (m: MoneyJson) => m.text ?? formatMoney(m.minor, m.currency);

const cap = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

/** "you" for the reader, their name for anyone else. */
function who(p: PersonJson | undefined, reader: string) {
  if (!p) return "someone";
  return p.user_id && p.user_id === reader ? "you" : p.name;
}

/** The settle-up as one reader sees it. */
export function settlementNotice(d: SettleDetails, reader: string): Notice {
  const legs = d.legs ?? [];
  const from = who(d.from, reader);
  const to = who(d.to, reader);
  const across = legs.length > 1;
  const even = d.amount.minor === 0;
  const where = across
    ? `${legs.length} groups`
    : (legs[0]?.group_name ?? "squareUp");

  const headline = even
    ? `${cap(from)} and ${to} are now square across ${where}.`
    : `${cap(from)} paid ${to} ${money(d.amount)}` +
      (d.method ? ` (${d.method.toLowerCase()})` : "") +
      (across ? `, settling up across ${where}.` : ` in ${where}.`);

  // Short "how" for the phone: each group's amount, and the method used.
  const short: string[] = [];
  if (across) {
    for (const l of legs) {
      short.push(
        `${l.group_name}: ${cap(who(l.from, reader))} owed ${
          who(l.to, reader)
        } ${money(l.suggested)}`,
      );
    }
    short.push("Only the difference changed hands.");
  } else if (legs[0]) {
    const l = legs[0];
    const readerInPayment = [l.from.user_id, l.to.user_id].includes(reader);
    short.push(
      d.simplified
        ? readerInPayment
          ? "Worked out with Simplify payments: the fewest payments that square the group."
          : `You come out square in ${l.group_name}, so with Simplify payments ${l.from.name} paid ${l.to.name} directly instead of going through you.`
        : `Worked out bill by bill between ${l.from.name} and ${l.to.name}.`,
    );
  }
  short.push("Full breakdown in your email.");

  const title = across ? `Settled up across ${where}` : `Settled up · ${where}`;
  const body = [headline, ...short].join("\n");

  // Full breakdown for the email.
  const lines: string[] = [headline, ""];
  for (const l of legs) {
    lines.push(`— ${l.group_name} —`);
    lines.push(
      `${cap(who(l.from, reader))} owed ${who(l.to, reader)} ${
        money(l.suggested)
      }.`,
    );
    const rec = l.recorded ?? [];
    if (rec.length > 1 || (rec[0] && rec[0].currency !== l.suggested.currency)) {
      for (const r of rec) {
        lines.push(
          `Saved in the group: ${cap(who(r.from, reader))} → ${
            who(r.to, reader)
          } ${money(r)}`,
        );
      }
    } else if (rec[0] && rec[0].minor !== l.suggested.minor) {
      lines.push(`Paid so far: ${money(rec[0])} (a part payment).`);
    }
    const how = (l.how ?? []).slice(0, MAX_LINES);
    if (how.length) {
      lines.push("", "How it was worked out:");
      for (const h of how) lines.push(`• ${h}`);
    }
    const plan = (l.plan ?? []).slice(0, MAX_LINES);
    if (plan.length > 1) {
      lines.push("", `All suggested payments in ${l.group_name}:`);
      for (const p of plan) lines.push(`• ${p}`);
    }
    lines.push("");
  }
  if (across) {
    lines.push(
      "Each group's payment is saved in that group, so every group is square, " +
        "but only the difference changed hands.",
      "",
    );
  }
  lines.push(...footer());

  return {
    title,
    body,
    subject: `squareUp: ${headline.replace(/\.$/, "")}`,
    text: lines.join("\n"),
    html: toHtml(lines),
    groupId: legs[0]?.group_id ?? null,
  };
}

export type ReminderRow = {
  member_id: string;
  user_id: string | null;
  name: string;
  currency: string;
  balance_minor: number;
};

/** Fewest payments that square balances (same rule as the app). */
export function simplifyDebts(balances: Map<string, number>) {
  const order = new Map([...balances.keys()].map((k, i) => [k, i]));
  const creditors: { k: string; a: number }[] = [];
  const debtors: { k: string; a: number }[] = [];
  for (const [k, v] of balances) {
    if (v > 0) creditors.push({ k, a: v });
    if (v < 0) debtors.push({ k, a: -v });
  }
  const sort = (x: { k: string; a: number }[]) =>
    x.sort((p, q) => q.a - p.a || order.get(p.k)! - order.get(q.k)!);
  const out: { from: string; to: string; amount: number }[] = [];
  while (creditors.length && debtors.length) {
    sort(creditors);
    sort(debtors);
    const c = creditors[0];
    const d = debtors[0];
    const a = Math.min(c.a, d.a);
    out.push({ from: d.k, to: c.k, amount: a });
    c.a -= a;
    d.a -= a;
    if (c.a === 0) creditors.shift();
    if (d.a === 0) debtors.shift();
  }
  return out;
}

/**
 * The reminder for [reader] (a user id) the day after [groupName] ended,
 * from everyone's balances there. Null when they have nothing to settle.
 */
export function reminderNotice(
  groupId: string,
  groupName: string,
  endDate: string,
  rows: ReminderRow[],
  reader: string,
): Notice | null {
  const me = rows.find((r) => r.user_id === reader);
  if (!me) return null;
  const byCurrency = new Map<string, Map<string, number>>();
  const names = new Map<string, ReminderRow>();
  for (const r of rows) {
    names.set(r.member_id, r);
    const b = byCurrency.get(r.currency) ?? new Map<string, number>();
    b.set(r.member_id, (b.get(r.member_id) ?? 0) + Number(r.balance_minor));
    byCurrency.set(r.currency, b);
  }
  const iOwe: string[] = [];
  const owedToMe: string[] = [];
  let reminded = false;
  for (const [currency, balances] of byCurrency) {
    for (const t of simplifyDebts(balances)) {
      const amount = formatMoney(t.amount, currency);
      if (t.from === me.member_id) {
        iOwe.push(`${names.get(t.to)?.name ?? "someone"} ${amount}`);
      } else if (t.to === me.member_id) {
        const debtor = names.get(t.from);
        owedToMe.push(`${debtor?.name ?? "someone"} owes you ${amount}`);
        if (debtor?.user_id) reminded = true;
      }
    }
  }
  if (!iOwe.length && !owedToMe.length) return null;

  const ended = `${groupName} ended on ${longDate(endDate)}.`;
  const parts: string[] = [];
  if (iOwe.length) parts.push(`You owe ${list(iOwe)}.`);
  if (owedToMe.length) {
    parts.push(
      `${cap(list(owedToMe))}.` +
        (reminded ? " We've sent them a reminder too." : ""),
    );
  }
  const ask = iOwe.length
    ? "Open squareUp to settle up: tap Settle up in the group."
    : "Open squareUp to send a request with your payment details.";
  const title = `Time to settle up · ${groupName}`;
  const body = [ended, ...parts, ask].join(" ");
  const lines = [ended, "", ...parts, "", ask, "",
    "Amounts use Simplify payments (the fewest payments that square the group). " +
    "The app shows the same, in your own currency.", "", ...footer()];
  return {
    title,
    body,
    subject: `squareUp: time to settle up for ${groupName}`,
    text: lines.join("\n"),
    html: toHtml(lines),
    groupId,
  };
}

function list(items: string[]) {
  if (items.length <= 1) return items.join("");
  return `${items.slice(0, -1).join(", ")} and ${items[items.length - 1]}`;
}

function longDate(iso: string) {
  const d = new Date(`${iso}T12:00:00Z`);
  if (isNaN(d.getTime())) return iso;
  return d.toLocaleDateString("en-GB", {
    weekday: "long",
    day: "numeric",
    month: "long",
    timeZone: "UTC",
  });
}

function footer() {
  return [
    "squareUp is free and never moves money: pay in your own banking app, " +
    "then record it in squareUp.",
    "Turn these emails off in squareUp: Profile > Account > Email me too.",
  ];
}

function esc(s: string) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function toHtml(lines: string[]) {
  const out: string[] = [];
  let inList = false;
  for (const l of lines) {
    if (l.startsWith("• ")) {
      if (!inList) out.push('<ul style="padding-left:18px;margin:4px 0">');
      inList = true;
      out.push(`<li>${esc(l.slice(2))}</li>`);
      continue;
    }
    if (inList) out.push("</ul>");
    inList = false;
    if (!l) continue;
    if (l.startsWith("— ") && l.endsWith(" —")) {
      out.push(
        `<h3 style="margin:18px 0 4px;color:#065F46">${esc(l.slice(2, -2))}</h3>`,
      );
    } else {
      out.push(`<p style="margin:6px 0">${esc(l)}</p>`);
    }
  }
  if (inList) out.push("</ul>");
  return `<div style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;font-size:15px;line-height:1.45;color:#111;max-width:560px">` +
    `<p style="font-weight:700;font-size:18px;color:#065F46;margin:0 0 12px">squareUp</p>` +
    out.join("") + `</div>`;
}

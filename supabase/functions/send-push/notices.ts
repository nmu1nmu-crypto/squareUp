// Wording for settle-up notices and end-of-trip reminders: the phone
// notification and the email. Pure functions, so they can be tested
// without Apple or an email service (notices_test.ts).

import {
  emailHtml,
  note,
  paragraph,
  payments,
  type Section,
  SITE,
  table,
} from "./email_html.ts";

export type MoneyJson = { minor: number; currency: string; text?: string };
/** One person, or a couple who settle together ([people] has both). */
export type PersonJson = {
  name: string;
  user_id: string | null;
  people?: { name: string; user_id: string | null }[];
};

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
    table?: Record<string, unknown>[];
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

/** Whether [reader] is this person, or half of this couple. */
const isReader = (p: PersonJson | undefined, reader: string) =>
  !!p &&
  (p.user_id === reader || (p.people ?? []).some((x) => x.user_id === reader));

/** "you" for the reader ("you & Alex" in a couple), else the name. */
function who(p: PersonJson | undefined, reader: string) {
  if (!p) return "someone";
  if (!isReader(p, reader)) return p.name;
  const partner = p.people?.find((x) => x.user_id !== reader);
  return partner ? `you & ${partner.name}` : "you";
}

/** The settle-up as one reader sees it. */
export function settlementNotice(
  d: SettleDetails,
  reader: string,
  now = new Date(),
): Notice {
  const legs = d.legs ?? [];
  const from = who(d.from, reader);
  const to = who(d.to, reader);
  const across = legs.length > 1;
  const even = d.amount.minor === 0;
  const where = across
    ? `${legs.length} groups`
    : (legs[0]?.group_name ?? "squareUp365");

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
    const readerInPayment = isReader(l.from, reader) ||
      isReader(l.to, reader);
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
    subject: `squareUp365: ${headline.replace(/\.$/, "")}`,
    text: lines.join("\n"),
    html: settlementHtml(
      d,
      reader,
      even
        ? `${cap(from)} and ${to} are now square`
        : `${cap(from)} paid ${to} ${money(d.amount)}`,
      now,
    ),
    groupId: legs[0]?.group_id ?? null,
  };
}

export type ReminderRow = {
  member_id: string;
  user_id: string | null;
  name: string;
  /** Null for half of a couple with no balance of their own. */
  currency: string | null;
  balance_minor: number;
  /** Shared by the two people of a couple, who settle as one. */
  couple_id?: string | null;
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
  // A couple counts as one: their balances are added together.
  const unit = (r: ReminderRow) => r.couple_id ?? r.member_id;
  const mine = unit(me);
  const byCurrency = new Map<string, Map<string, number>>();
  const people = new Map<string, Map<string, ReminderRow>>();
  for (const r of rows) {
    const id = unit(r);
    const in_ = people.get(id) ?? new Map<string, ReminderRow>();
    in_.set(r.member_id, r);
    people.set(id, in_);
    if (!r.currency) continue;
    const b = byCurrency.get(r.currency) ?? new Map<string, number>();
    b.set(id, (b.get(id) ?? 0) + Number(r.balance_minor));
    byCurrency.set(r.currency, b);
  }
  const of = (id: string) => [...(people.get(id)?.values() ?? [])];
  const name = (id: string) =>
    of(id).map((r) => r.name).join(" & ") || "someone";
  const partner = of(mine).find((r) => r.member_id !== me.member_id);
  const us = partner ? `you & ${partner.name}` : "you";
  const iOwe: string[] = [];
  const owedToMe: string[] = [];
  let reminded = false;
  for (const [currency, balances] of byCurrency) {
    for (const t of simplifyDebts(balances)) {
      const amount = formatMoney(t.amount, currency);
      if (t.from === mine) {
        iOwe.push(`${name(t.to)} ${amount}`);
      } else if (t.to === mine) {
        const debtors = of(t.from);
        owedToMe.push(
          `${name(t.from)} ${debtors.length > 1 ? "owe" : "owes"} ${us} ${amount}`,
        );
        if (debtors.some((r) => r.user_id)) reminded = true;
      }
    }
  }
  if (!iOwe.length && !owedToMe.length) return null;

  const ended = `${groupName} ended on ${longDate(endDate)}.`;
  const parts: string[] = [];
  if (iOwe.length) parts.push(`${cap(us)} owe ${list(iOwe)}.`);
  if (owedToMe.length) {
    parts.push(
      `${cap(list(owedToMe))}.` +
        (reminded ? " We've sent them a reminder too." : ""),
    );
  }
  const ask = iOwe.length
    ? "Open squareUp365 to settle up: tap Settle up in the group."
    : "Open squareUp365 to send a request with your payment details.";
  const title = `Time to settle up · ${groupName}`;
  const body = [ended, ...parts, ask].join(" ");
  const lines = [ended, "", ...parts, "", ask, "",
    "Amounts use Simplify payments (the fewest payments that square the group). " +
    "The app shows the same, in your own currency.", "", ...footer()];
  return {
    title,
    body,
    subject: `squareUp365: time to settle up for ${groupName}`,
    text: lines.join("\n"),
    html: emailHtml({
      preheader: body,
      eyebrow: `Time to settle up · ${groupName}`,
      headline: iOwe.length
        ? `${cap(us)} owe ${list(iOwe)}`
        : cap(list(owedToMe)),
      sub: ended,
      sections: [{
        html: paragraph(parts.join(" ")) + paragraph(ask) +
          note(
            "Amounts use Simplify payments (the fewest payments that square " +
              "the group). The app shows the same, in your own currency.",
          ),
      }],
      button: { text: "Settle up in squareUp365", href: SITE },
      reason: `You're getting this because ${groupName} on squareUp365 ended and ` +
        "you still have money to settle there.",
    }),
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
    "squareUp365 never moves money: pay in your own banking app, " +
    "then record it in squareUp365.",
    "Turn these emails off in squareUp365: Profile > Account > Email me too.",
  ];
}

function longDateTime(d: Date) {
  return d.toLocaleDateString("en-GB", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "Europe/London",
  });
}

/** The settle-up email: amount, then each group's working as a table. */
function settlementHtml(
  d: SettleDetails,
  reader: string,
  headline: string,
  now: Date,
) {
  const legs = d.legs ?? [];
  const across = legs.length > 1;
  const iGetPaid = isReader(d.to, reader);
  const iPay = isReader(d.from, reader);
  const sections: Section[] = [];

  if (across) {
    sections.push({
      title: "What each group added up to",
      html: table(
        ["Group", "Who owed whom", "Amount"],
        legs.map((l) => ({
          cells: [
            l.group_name,
            `${cap(who(l.from, reader))} → ${who(l.to, reader)}`,
            money(l.suggested),
          ],
        })),
      ) +
        note(
          "Each group's payment is saved in that group, so every group is " +
            "square, but only the difference changed hands.",
        ),
    });
  }

  for (const l of legs) {
    const rows = (l.table ?? []) as Record<string, string | number | null>[];
    const parts: string[] = [];
    if (d.simplified && rows.length && "balance" in rows[0]) {
      parts.push(paragraph(
        "squareUp365 adds up what each person paid and what their share of " +
          "the bills was. Paid more than your share: you're owed the " +
          "difference. Paid less: you owe it. Then it finds the fewest " +
          "payments that bring everyone to zero.",
      ));
      parts.push(table(
        ["Person", "Paid", "Share", "Balance"],
        rows.map((r) => ({
          cells: [
            r.user_id === reader ? `${r.name} (you)` : String(r.name),
            String(r.paid === "0" ? "–" : r.paid),
            String(r.share === "0" ? "–" : r.share),
            String(r.balance) +
            (r.settled ? ` (after ${r.settled} settled)` : ""),
          ],
          highlight: r.user_id === reader,
          tone: Number(r.sign ?? 0),
        })),
      ));
    } else if (rows.length && "bill" in rows[0]) {
      parts.push(paragraph(
        `Bill by bill, each person's share of what the other paid:`,
      ));
      parts.push(table(
        ["Bill", "Who owes", "Amount"],
        rows.map((r) => ({
          cells: [String(r.bill), String(r.owes), String(r.amount)],
        })),
      ));
    } else {
      for (const h of l.how ?? []) parts.push(paragraph(h));
    }
    const plan = l.plan ?? [];
    if (plan.length) {
      parts.push(
        `<div style="font-size:13px;font-weight:600;margin:16px 0 8px">Payments that square ${
          l.group_name.replace(/[<>&"]/g, "")
        }</div>`,
      );
      parts.push(payments(plan.map((p) => ({
        text: p,
        // "Sam pays Ann", or "Sam & Alex pay Ann" for a couple.
        mine: ["pays", "pay"].some((v) =>
          p.startsWith(`${l.from.name} ${v} ${l.to.name}`)
        ),
      }))));
    }
    sections.push({
      title: across ? `How ${l.group_name} was worked out` : "How it was worked out",
      html: parts.join(""),
    });
  }

  const method = d.method ? `${d.method} · ` : "";
  return emailHtml({
    preheader: `${headline} See how it was worked out.`,
    eyebrow: across
      ? `Settled up across ${legs.length} groups`
      : `Settled up · ${legs[0]?.group_name ?? ""}`,
    headline,
    sub: `${method}recorded ${longDateTime(now)}`,
    amount: d.amount.minor === 0 ? undefined : {
      text: money(d.amount),
      label: iGetPaid ? "You received" : iPay ? "You paid" : "Amount paid",
      tone: iPay ? "owe" : "good",
    },
    sections,
    button: { text: "Open squareUp365", href: SITE },
    reason: `You're getting this because you're in ${
      legs.map((l) => l.group_name).join(", ")
    } on squareUp365 and this settle-up involves you.`,
  });
}

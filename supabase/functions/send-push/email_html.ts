// The look of squareUp's emails: a light card with the logo on a dark green
// bar, a big headline, then sections, then a footer with why you got it and
// the legal links. Table-based with inline styles, because that's what Gmail,
// Outlook and Apple Mail all render the same way.

export const SITE = "https://squareup-split.pages.dev";
const LOGO = `${SITE}/icon-512.png`;
const GREEN = "#065F46";
const DARK = "#064E3B";
const MINT = "#ECFDF5";
const INK = "#111827";
const MUTED = "#6B7280";
const LINE = "#E5E7EB";
const OWE = "#B91C1C";

export function esc(s: string) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

export type Section = { title?: string; html: string };

export function emailHtml(o: {
  preheader: string;
  eyebrow: string;
  headline: string;
  sub?: string;
  amount?: { text: string; label: string; tone?: "good" | "owe" };
  sections: Section[];
  button?: { text: string; href: string };
  reason: string;
}) {
  const amount = o.amount
    ? `<tr><td style="padding:4px 28px 8px">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:${MINT};border-radius:12px">
    <tr><td align="center" style="padding:18px 12px">
      <div style="font-size:13px;color:${MUTED};letter-spacing:.3px">${esc(o.amount.label)}</div>
      <div style="font-size:34px;font-weight:700;color:${
      o.amount.tone === "owe" ? OWE : GREEN
    };margin-top:4px">${esc(o.amount.text)}</div>
    </td></tr>
  </table></td></tr>`
    : "";
  const sections = o.sections.map((s) =>
    `<tr><td style="padding:20px 28px 0">
  ${
      s.title
        ? `<div style="font-size:15px;font-weight:700;color:${INK};padding-bottom:8px;border-bottom:1px solid ${LINE};margin-bottom:10px">${
          esc(s.title)
        }</div>`
        : ""
    }
  ${s.html}
</td></tr>`
  ).join("");
  const button = o.button
    ? `<tr><td align="center" style="padding:26px 28px 4px">
  <a href="${esc(o.button.href)}" style="display:inline-block;background:${GREEN};color:#ffffff;text-decoration:none;font-weight:600;font-size:15px;padding:12px 26px;border-radius:999px">${
      esc(o.button.text)
    }</a></td></tr>`
    : "";
  const year = new Date().getUTCFullYear();

  return `<!DOCTYPE html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light">
<title>${esc(o.headline)}</title>
</head>
<body style="margin:0;padding:0;background:#F3F4F6;-webkit-text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">${esc(o.preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F3F4F6">
<tr><td align="center" style="padding:24px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:16px;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:${INK}">
  <tr><td style="background:${DARK};padding:18px 28px">
    <table role="presentation" cellpadding="0" cellspacing="0"><tr>
      <td style="vertical-align:middle"><img src="${LOGO}" width="36" height="36" alt="sU" style="display:block;border-radius:9px;border:0"></td>
      <td style="vertical-align:middle;padding-left:12px;font-size:21px;font-weight:700;color:#ffffff;letter-spacing:-.2px">square<span style="color:#6EE7B7">Up</span></td>
    </tr></table>
  </td></tr>
  <tr><td style="padding:28px 28px 6px">
    <div style="font-size:12px;font-weight:700;letter-spacing:1px;text-transform:uppercase;color:${GREEN}">${
    esc(o.eyebrow)
  }</div>
    <div style="font-size:24px;line-height:1.25;font-weight:700;margin-top:6px">${
    esc(o.headline)
  }</div>
    ${
    o.sub
      ? `<div style="font-size:14px;color:${MUTED};margin-top:6px">${
        esc(o.sub)
      }</div>`
      : ""
  }
  </td></tr>
  ${amount}
  ${sections}
  ${button}
  <tr><td style="padding:28px 28px 26px">
    <div style="border-top:1px solid ${LINE};padding-top:18px;font-size:12px;line-height:1.6;color:${MUTED}">
      ${esc(o.reason)}<br>
      squareUp is free and never moves money: you pay in your own banking app, then record it in squareUp.<br><br>
      Don't want these emails? In the app, go to Profile › Account and turn off <b>Email me too</b>.<br><br>
      <a href="${SITE}/privacy.html" style="color:${MUTED}">Privacy policy</a> &nbsp;·&nbsp;
      <a href="${SITE}/terms.html" style="color:${MUTED}">Terms</a> &nbsp;·&nbsp;
      <a href="${SITE}/support.html" style="color:${MUTED}">Help</a> &nbsp;·&nbsp;
      <a href="mailto:info@squareup365.com" style="color:${MUTED}">info@squareup365.com</a><br>
      © ${year} squareUp365. All rights reserved.
    </div>
  </td></tr>
</table>
</td></tr></table>
</body></html>`;
}

export function paragraph(text: string) {
  return `<p style="margin:0 0 10px;font-size:15px;line-height:1.5;color:${INK}">${
    esc(text)
  }</p>`;
}

export function note(text: string) {
  return `<p style="margin:8px 0 0;font-size:13px;line-height:1.5;color:${MUTED}">${
    esc(text)
  }</p>`;
}

/** A simple table: header row, then rows. [highlight] bolds a row. */
export function table(
  head: string[],
  rows: { cells: string[]; highlight?: boolean; tone?: number }[],
) {
  const th = head.map((h, i) =>
    `<th align="${
      i === 0 ? "left" : "right"
    }" style="font-size:12px;font-weight:600;color:${MUTED};padding:6px 4px;border-bottom:1px solid ${LINE}">${
      esc(h)
    }</th>`
  ).join("");
  const tr = rows.map((r) =>
    `<tr${r.highlight ? ` style="background:${MINT}"` : ""}>${
      r.cells.map((c, i) => {
        const last = i === r.cells.length - 1;
        const color = last && r.tone
          ? (r.tone < 0 ? OWE : GREEN)
          : INK;
        return `<td align="${
          i === 0 ? "left" : "right"
        }" style="font-size:14px;padding:8px 4px;border-bottom:1px solid ${LINE};color:${color};${
          r.highlight || last ? "font-weight:600;" : ""
        }white-space:${i === 0 ? "normal" : "nowrap"}">${esc(c)}</td>`;
      }).join("")
    }</tr>`
  ).join("");
  return `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse">
<tr>${th}</tr>${tr}</table>`;
}

/** Arrow list: "Cat → Ann £30.00". */
export function payments(items: { text: string; mine?: boolean }[]) {
  return items.map((i) =>
    `<div style="font-size:14px;padding:7px 10px;margin-bottom:6px;border-radius:8px;background:${
      i.mine ? MINT : "#F9FAFB"
    };${i.mine ? "font-weight:600;" : ""}">${esc(i.text)}</div>`
  ).join("");
}

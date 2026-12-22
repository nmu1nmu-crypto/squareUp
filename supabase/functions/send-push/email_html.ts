// The look of squareUp365's emails: a dark charcoal page with the logo and
// headline centred, a white pill button, content in rounded cards, and a
// footer with the legal links and App Store / Google Play badges.
// Table-based with inline styles, because that's what Gmail, Outlook and
// Apple Mail all render the same way.

export const SITE = "https://squareup365.com";
const LOGO = `${SITE}/icon-512.png`;
const BADGES = `${SITE}/email`;
const APP_STORE_URL = Deno.env.get("APP_STORE_URL") || SITE;
const PLAY_URL = "https://play.google.com/store/apps/details?id=app.squareup.split";

const BG = "#212121";
const CARD = "#2F2F2F";
const INK = "#ECECEC";
const MUTED = "#A3A3A3";
const LINE = "#3D3D3D";
const MINE = "#1E3A32"; // your row, a dark emerald tint
const GOOD = "#6EE7B7";
const OWE = "#FF8A9B";
const FONT =
  "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";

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
    ? `<tr><td align="center" style="padding:22px 24px 0">
  <div style="font-size:13px;color:${MUTED}">${esc(o.amount.label)}</div>
  <div style="font-size:40px;font-weight:600;letter-spacing:-.5px;color:${
      o.amount.tone === "owe" ? OWE : GOOD
    };margin-top:2px">${esc(o.amount.text)}</div>
</td></tr>`
    : "";
  const button = o.button
    ? `<tr><td align="center" style="padding:26px 24px 8px">
  <a href="${esc(o.button.href)}" style="display:inline-block;background:#F4F4F4;color:#0D0D0D;text-decoration:none;font-weight:500;font-size:16px;padding:14px 30px;border-radius:999px">${
      esc(o.button.text)
    }</a></td></tr>`
    : "";
  const sections = o.sections.map((s) =>
    `<tr><td style="padding:16px 16px 0">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:${CARD};border-radius:20px">
  <tr><td style="padding:20px 20px 18px">
  ${
      s.title
        ? `<div style="font-size:17px;font-weight:600;color:${INK};padding-bottom:12px">${
          esc(s.title)
        }</div>`
        : ""
    }
  ${s.html}
  </td></tr></table>
</td></tr>`
  ).join("");
  const year = new Date().getUTCFullYear();
  const link = `color:${INK};text-decoration:underline`;

  return `<!DOCTYPE html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><meta name="supported-color-schemes" content="dark">
<title>${esc(o.headline)}</title>
</head>
<body style="margin:0;padding:0;background:${BG};-webkit-text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">${esc(o.preheader)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="${BG}" style="background:${BG}">
<tr><td align="center" style="padding:0 8px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:580px;font-family:${FONT};color:${INK}">
  <tr><td align="center" style="padding:40px 24px 0">
    <table role="presentation" cellpadding="0" cellspacing="0"><tr>
      <td style="vertical-align:middle"><img src="${LOGO}" width="34" height="34" alt="" style="display:block;border-radius:9px;border:0"></td>
      <td style="vertical-align:middle;padding-left:10px;font-size:24px;font-weight:600;color:#ffffff;letter-spacing:-.3px">square<span style="color:${GOOD}">Up</span><span style="font-weight:400;color:${MUTED}">365</span></td>
    </tr></table>
  </td></tr>
  <tr><td align="center" style="padding:36px 24px 0">
    <div style="font-size:12px;font-weight:600;letter-spacing:1.2px;text-transform:uppercase;color:${GOOD}">${
    esc(o.eyebrow)
  }</div>
    <div style="font-size:30px;line-height:1.25;font-weight:500;color:#ffffff;margin-top:10px">${
    esc(o.headline)
  }</div>
    ${
    o.sub
      ? `<div style="font-size:17px;line-height:1.5;color:${MUTED};margin-top:12px">${
        esc(o.sub)
      }</div>`
      : ""
  }
  </td></tr>
  ${amount}
  ${button}
  ${sections}
  <tr><td style="padding:44px 24px 0">
    <div style="border-top:1px solid ${LINE};height:1px;line-height:1px;font-size:1px">&nbsp;</div>
  </td></tr>
  <tr><td style="padding:30px 24px 0;font-size:26px;font-weight:700;color:#ffffff;letter-spacing:-.4px">square<span style="color:${GOOD}">Up</span><span style="font-weight:400;color:${MUTED}">365</span></td></tr>
  <tr><td style="padding:18px 24px 0">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
      <td width="50%" valign="top" style="font-size:14px;line-height:1.7;color:${INK};padding-right:12px">
        squareUp365<br>Split bills with friends<br>
        <a href="mailto:info@squareup365.com" style="${link}">info@squareup365.com</a>
      </td>
      <td width="50%" valign="top" style="font-size:14px;line-height:1.7;color:${INK}">
        <a href="${SITE}/support.html" style="${link}">Help</a><br>
        <a href="${SITE}/privacy.html" style="${link}">Privacy</a> · <a href="${SITE}/terms.html" style="${link}">Terms</a><br>
        squareUp365 © ${year}
      </td>
    </tr></table>
  </td></tr>
  <tr><td style="padding:26px 24px 0">
    <a href="${esc(APP_STORE_URL)}" style="text-decoration:none"><img src="${BADGES}/app-store.png" height="40" alt="Download on the App Store" style="height:40px;width:auto;border:0;display:inline-block;vertical-align:middle"></a>
    &nbsp;
    <a href="${PLAY_URL}" style="text-decoration:none"><img src="${BADGES}/google-play.png" height="40" alt="Get it on Google Play" style="height:40px;width:auto;border:0;display:inline-block;vertical-align:middle"></a>
  </td></tr>
  <tr><td style="padding:26px 24px 44px;font-size:12px;line-height:1.6;color:${MUTED}">
    ${esc(o.reason)} squareUp365 never moves money: you pay in your own banking app, then record it in squareUp365.
    Don't want these emails? In the app, go to Profile › Account and turn off <b>Email me too</b>.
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
    `<tr${r.highlight ? ` style="background:${MINE}"` : ""}>${
      r.cells.map((c, i) => {
        const last = i === r.cells.length - 1;
        const color = last && r.tone
          ? (r.tone < 0 ? OWE : GOOD)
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
      i.mine ? MINE : "#262626"
    };${i.mine ? "font-weight:600;" : ""}">${esc(i.text)}</div>`
  ).join("");
}

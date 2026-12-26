// Reads a forwarded booking confirmation into the fields of an expense.
//
// Written for the emails venues actually send (Padelstars, Playtomic, MATCHi,
// leisure centres...), not for one sender: it looks for the total, a date
// with a start and end time, a booking reference, the venue and the court.
// Anything it can't find is left out; only the price is required.

export type Parsed =
  | { kind: "gmail_code"; gmail_code: string | null; gmail_link: string | null }
  | { kind: "unreadable"; detail: string }
  | {
    // "Your court booking has been cancelled": cross out the expense for
    // that booking. Matched on the reference, else on the date and time.
    kind: "cancellation";
    external_ref: string | null;
    booking_date: string | null;
    booking_start: string | null;
    booking_end: string | null;
    venue_name: string | null;
  }
  | {
    kind: "booking";
    description: string;
    notes: string | null;
    category_id: string;
    currency: string;
    amount_minor: number;
    expense_date: string;
    venue_name: string | null;
    venue_address: string | null;
    booking_date: string | null;
    booking_start: string | null;
    booking_end: string | null;
    external_ref: string | null;
    /** The booking system's own id for the booking (Nettla's "Manage"
     *  link), which is what its cancellation email calls the reference. */
    booking_ref: string | null;
  };

export type Email = {
  fromName: string;
  fromEmail: string;
  subject: string;
  text: string;
  html: string;
  /** When the email was sent; used to work out the year of "Sun 27 Dec". */
  date: Date;
  messageId?: string;
};

const MONTHS = [
  "jan", "feb", "mar", "apr", "may", "jun",
  "jul", "aug", "sep", "oct", "nov", "dec",
];

const SYMBOLS: Record<string, string> = {
  "£": "GBP", "€": "EUR", "$": "USD", "US$": "USD", "A$": "AUD",
  "AU$": "AUD", "C$": "CAD", "CA$": "CAD", "NZ$": "NZD", "CHF": "CHF",
  "GBP": "GBP", "EUR": "EUR", "USD": "USD", "AUD": "AUD", "CAD": "CAD",
  "NZD": "NZD", "SEK": "SEK", "NOK": "NOK", "DKK": "DKK", "AED": "AED",
};
const CUR = "(US\\$|A\\$|AU\\$|C\\$|CA\\$|NZ\\$|[£€$]|GBP|EUR|USD|AUD|CAD|NZD|CHF|SEK|NOK|DKK|AED)";
const NUM = "(\\d{1,3}(?:[,\\s]\\d{3})*(?:[.,]\\d{2})?|\\d+(?:[.,]\\d{2})?)";
const MONEY_BEFORE = new RegExp(`${CUR}\\s?${NUM}(?![\\d])`, "g");
const MONEY_AFTER = new RegExp(`(?<![\\d.,])${NUM}\\s?${CUR}(?![A-Za-z])`, "g");

const SPORTS = [
  "padel", "tennis", "squash", "badminton", "pickleball", "golf",
  "football", "five-a-side", "5-a-side", "cricket", "bowling", "climbing",
  "table tennis", "basketball", "netball", "hockey", "swim",
];

/** Turns an HTML email into lines of text, one table row or block per line. */
export function htmlToText(html: string): string {
  return html
    .replace(/<(script|style|head)[\s\S]*?<\/\1>/gi, "")
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/(td|th)>/gi, "\t")
    .replace(/<\/(p|div|tr|li|h[1-6]|table|section)>/gi, "\n")
    .replace(/<[^>]+>/g, "")
    .replace(/&nbsp;|&#160;/gi, " ")
    .replace(/&pound;|&#163;/gi, "£")
    .replace(/&euro;|&#8364;/gi, "€")
    .replace(/&amp;/gi, "&")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;|&rsquo;|&#8217;/gi, "'")
    .replace(/&ndash;|&#8211;/gi, "–")
    .replace(/&mdash;|&#8212;/gi, "—")
    .replace(/&#(\d+);/g, (_, n) => String.fromCharCode(Number(n)));
}

function lines(text: string): string[] {
  return text
    .split(/\r?\n/)
    .map((l) => l.replace(/[ \t\u00a0]+/g, " ").trim())
    // Quoted forwards start lines with ">".
    .map((l) => l.replace(/^(>\s?)+/, ""))
    .filter((l) => l.length > 0);
}

function toMinor(num: string): number {
  let s = num.replace(/\s/g, "");
  // "1.234,56" or "91,20" (European) → "1234.56" / "91.20"
  if (/,\d{2}$/.test(s)) s = s.replace(/\./g, "").replace(",", ".");
  else s = s.replace(/,/g, "");
  return Math.round(Number(s) * 100);
}

type Money = { currency: string; minor: number };

function moneyIn(line: string): Money[] {
  const out: Money[] = [];
  for (const m of line.matchAll(MONEY_BEFORE)) {
    out.push({ currency: SYMBOLS[m[1]], minor: toMinor(m[2]) });
  }
  if (out.length === 0) {
    for (const m of line.matchAll(MONEY_AFTER)) {
      out.push({ currency: SYMBOLS[m[2]], minor: toMinor(m[1]) });
    }
  }
  return out.filter((x) => x.currency && x.minor > 0);
}

const TOTAL_LABEL =
  /^(grand total|total( (paid|price|amount|cost|charged|due|to pay))?|amount (paid|charged|due)|you paid|price paid|order total|booking total)\b/i;

/** The total: the last "Total" line with an amount, else the biggest amount. */
export function findTotal(ls: string[]): Money | null {
  let found: Money | null = null;
  ls.forEach((l, i) => {
    if (!TOTAL_LABEL.test(l)) return;
    let amounts = moneyIn(l);
    if (amounts.length === 0 && i + 1 < ls.length) amounts = moneyIn(ls[i + 1]);
    if (amounts.length > 0) found = amounts[amounts.length - 1];
  });
  if (found) return found;
  const all = ls.flatMap(moneyIn);
  if (all.length === 0) return null;
  return all.reduce((a, b) => (b.minor > a.minor ? b : a));
}

const pad = (n: number) => String(n).padStart(2, "0");
const iso = (y: number, m: number, d: number) => `${y}-${pad(m)}-${pad(d)}`;

/** "5pm", "17:00", "5.30 pm" → "17:00" / "17:30". */
function time(h: string, m: string | undefined, ampm: string | undefined) {
  let hh = Number(h);
  const mm = m ? Number(m) : 0;
  const ap = ampm?.toLowerCase();
  if (ap === "pm" && hh < 12) hh += 12;
  if (ap === "am" && hh === 12) hh = 0;
  if (hh > 23 || mm > 59) return null;
  return `${pad(hh)}:${pad(mm)}`;
}

const T = "(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm)?";
const RANGE = new RegExp(`\\b${T}\\s*(?:-|–|—|to|until)\\s*${T}\\b`, "i");
const SINGLE = new RegExp(`\\b(?:at|from|@)?\\s*(\\d{1,2})[:.](\\d{2})\\s*(am|pm)?\\b`, "i");

/** Picks the year that puts the day nearest after the email (allowing for a
 *  confirmation sent a little after the game). */
function inferYear(month: number, day: number, sent: Date): number {
  const y = sent.getUTCFullYear();
  const sentDay = Date.UTC(y, sent.getUTCMonth(), sent.getUTCDate());
  for (const cand of [y - 1, y, y + 1]) {
    const t = Date.UTC(cand, month - 1, day);
    if (t >= sentDay - 60 * 86400000) return cand;
  }
  return y;
}

type Slot = { date: string; start: string | null; end: string | null; line: number };

/** The booking's date and times. */
export function findSlot(ls: string[], sent: Date): Slot | null {
  const wordDate = new RegExp(
    "\\b(?:(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*,?\\s+)?(\\d{1,2})(?:st|nd|rd|th)?\\s+(" +
      MONTHS.join("|") + ")[a-z]*\\.?,?\\s*(\\d{4})?",
    "i",
  );
  const usDate = new RegExp(
    "\\b(" + MONTHS.join("|") + ")[a-z]*\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?,?\\s*(\\d{4})?",
    "i",
  );
  const numDate = /\b(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\b/;
  const isoDate = /\b(\d{4})-(\d{2})-(\d{2})\b/;

  for (let i = 0; i < ls.length; i++) {
    const l = ls[i];
    let y: number | undefined, m: number | undefined, d: number | undefined;
    let rest = l;
    let mt: RegExpMatchArray | null;
    if ((mt = l.match(isoDate))) {
      [y, m, d] = [Number(mt[1]), Number(mt[2]), Number(mt[3])];
    } else if ((mt = l.match(wordDate))) {
      d = Number(mt[1]);
      m = MONTHS.indexOf(mt[2].toLowerCase().slice(0, 3)) + 1;
      y = mt[3] ? Number(mt[3]) : undefined;
    } else if ((mt = l.match(usDate))) {
      m = MONTHS.indexOf(mt[1].toLowerCase().slice(0, 3)) + 1;
      d = Number(mt[2]);
      y = mt[3] ? Number(mt[3]) : undefined;
    } else if ((mt = l.match(numDate))) {
      // UK order: day/month/year.
      d = Number(mt[1]);
      m = Number(mt[2]);
      y = Number(mt[3]);
      if (y < 100) y += 2000;
    }
    if (!mt || !m || !d || m < 1 || m > 12 || d < 1 || d > 31) continue;
    // Skip the "Date:" line of a forwarded message's header.
    if (/^(date|sent):/i.test(l)) continue;
    y ??= inferYear(m, d, sent);
    rest = l.slice((mt.index ?? 0) + mt[0].length);
    // Times on the same line, else the next line.
    let start: string | null = null, end: string | null = null;
    for (const cand of [rest, ls[i + 1] ?? ""]) {
      const r = cand.match(RANGE);
      if (r && (r[2] || r[3] || r[5] || r[6])) {
        start = time(r[1], r[2], r[3] ?? r[6]);
        end = time(r[4], r[5], r[6]);
        break;
      }
      const s = cand.match(SINGLE);
      if (s) {
        start = time(s[1], s[2], s[3]);
        break;
      }
    }
    return { date: iso(y, m, d), start, end: start ? end : null, line: i };
  }
  return null;
}

const REF =
  /\b(?:booking\s+)?(?:reference|ref(?:erence)?\s*(?:no\.?|number|#)|booking\s+(?:id|number|no\.?|code)|confirmation\s+(?:number|code|no\.?)|order\s+(?:number|no\.?|id))\s*[:#]?\s*([A-Za-z0-9][A-Za-z0-9-]{3,59})/i;

export function findReference(ls: string[]): string | null {
  for (let i = 0; i < ls.length; i++) {
    const m = ls[i].match(REF);
    if (m && /\d/.test(m[1])) return m[1];
    // Label on its own line, value on the next.
    if (/^(booking )?(reference|ref|booking id|confirmation number)[:#]?$/i.test(ls[i])) {
      const v = ls[i + 1]?.match(/^([A-Za-z0-9][A-Za-z0-9-]{3,59})$/);
      if (v && /\d/.test(v[1])) return v[1];
    }
  }
  return null;
}

const COURT = /\b(court|pitch|lane|table|bay|rink)\s*(\d{1,3}[a-z]?)\b/i;

function cleanFromName(name: string): string {
  return name.replace(/^"|"$/g, "").replace(/\s*(no-?reply|team|bookings?)$/i, "").trim();
}

/** "---------- Forwarded message ---------" header of a hand-forwarded email. */
function forwardedHeader(ls: string[]) {
  const i = ls.findIndex((l) => /forwarded message|original message|begin forwarded message/i.test(l));
  if (i < 0) return null;
  const head = ls.slice(i + 1, i + 8);
  const from = head.find((l) => /^from:/i.test(l))?.replace(/^from:\s*/i, "");
  const subject = head.find((l) => /^subject:/i.test(l))?.replace(/^subject:\s*/i, "");
  const date = head.find((l) => /^(date|sent):/i.test(l))?.replace(/^(date|sent):\s*/i, "");
  return {
    fromName: from ? from.replace(/<[^>]*>/, "").replace(/"/g, "").trim() : undefined,
    subject,
    date: date ? new Date(date.replace(/ at /, " ")) : undefined,
  };
}

export function parseEmail(e: Email): Parsed {
  const subject = e.subject.trim();
  if (
    /forwarding-noreply@google\.com/i.test(e.fromEmail) ||
    /gmail forwarding confirmation/i.test(subject)
  ) {
    const body = e.text || htmlToText(e.html);
    const code = body.match(/confirmation code:\s*(\d{6,12})/i)?.[1] ??
      subject.match(/\(#(\d{6,12})\)/)?.[1] ?? null;
    const link = body.match(/https:\/\/mail(?:-settings)?\.google\.com\/mail\/[^\s<>"')\]]+/)?.[0]
      ?.replace(/&amp;/g, "&") ?? null;
    return { kind: "gmail_code", gmail_code: code, gmail_link: link };
  }

  const fromHtml = e.html ? lines(htmlToText(e.html)) : [];
  const fromText = e.text ? lines(e.text) : [];
  // HTML keeps table rows together ("Total  £91.20"); fall back to text.
  let ls = fromHtml.length ? fromHtml : fromText;

  if (isCancellation(subject, ls)) {
    const fwd = forwardedHeader(ls);
    const sent = fwd?.date && !isNaN(fwd.date.getTime()) ? fwd.date : e.date;
    const slot = findSlot(ls, sent);
    let venue: string | null = null;
    if (slot) {
      const next = ls[slot.line + 1];
      if (next && !COURT.test(next) && !REF.test(next) && next.length <= 80) venue = next;
    }
    return {
      kind: "cancellation",
      external_ref: findReference(ls),
      booking_date: slot?.date ?? null,
      booking_start: slot?.start ?? null,
      booking_end: slot?.start && slot.end ? slot.end : null,
      venue_name: venue,
    };
  }

  let total = findTotal(ls);
  if (!total && fromText.length && ls !== fromText) {
    ls = fromText;
    total = findTotal(ls);
  }
  if (!total) {
    return { kind: "unreadable", detail: "Could not find a price in this email." };
  }

  const fwd = forwardedHeader(ls);
  const sender = cleanFromName(fwd?.fromName || e.fromName || e.fromEmail.split("@")[0]);
  const origSubject = (fwd?.subject || subject).replace(/^((fwd?|fw|re):\s*)+/i, "").trim();
  const sent = fwd?.date && !isNaN(fwd.date.getTime()) ? fwd.date : e.date;
  const slot = findSlot(ls, sent);
  const ref = findReference(ls);
  // Newsletters and offers ("fully booked", "£15 per session") come from the
  // same senders. A real booking has a reference or a date and time.
  if (!ref && !slot?.start) {
    return { kind: "unreadable", detail: "This doesn't look like a booking confirmation." };
  }
  const court = ls.join("\n").match(COURT);
  const courtText = court ? `${court[1][0].toUpperCase()}${court[1].slice(1).toLowerCase()} ${court[2].toUpperCase()}` : null;

  // Venue: the first plain line just after the date ("Padelstars, Chigwell").
  let venue: string | null = null;
  if (slot) {
    for (const l of ls.slice(slot.line + 1, slot.line + 4)) {
      if (COURT.test(l) || REF.test(l) || moneyIn(l).length || RANGE.test(l)) continue;
      if (/^(manage|add to calendar|cancel|view|directions)/i.test(l)) continue;
      if (l.length >= 3 && l.length <= 80 && /[a-z]/i.test(l)) {
        venue = l;
        break;
      }
    }
  }
  venue ??= sender || null;
  // Address: the line under a "Location" / "Address" heading.
  let address: string | null = null;
  const ai = ls.findIndex((l) => /^(location|address|venue address|where)[:]?$/i.test(l));
  if (ai >= 0 && ls[ai + 1] && ls[ai + 1].length <= 300) address = ls[ai + 1];

  const all = `${origSubject}\n${ls.join("\n")}`.toLowerCase();
  const sport = SPORTS.find((s) => all.includes(s));
  const isBooking = /\bbook(ed|ing)\b|\breservation\b|\breserved\b/.test(all);
  let description: string;
  if (sport && isBooking) {
    const name = sport[0].toUpperCase() + sport.slice(1);
    description = `${name} booking${courtText ? ` – ${courtText}` : ""}`;
  } else if (isBooking) {
    description = `Booking – ${venue ?? origSubject}`;
  } else {
    description = origSubject || `From ${sender}`;
  }

  const noteBits = [
    `Added from a forwarded email${sender ? ` from ${sender}` : ""}.`,
    court && courtText && !description.includes(courtText) ? courtText : null,
    slot?.start && !slot.end ? `Starts ${slot.start}` : null,
    ref ? `Reference: ${ref}` : null,
  ].filter(Boolean);

  return {
    kind: "booking",
    description: description.slice(0, 140),
    notes: noteBits.join("\n"),
    category_id: sport === "padel" ? "padel" : sport ? "sport" : "general",
    currency: total.currency,
    amount_minor: total.minor,
    // The day it was booked and paid (when the email came), like an expense
    // added by hand; the day it's played is booking_date.
    expense_date: iso(e.date.getUTCFullYear(), e.date.getUTCMonth() + 1, e.date.getUTCDate()),
    venue_name: venue?.slice(0, 200) ?? null,
    venue_address: venue ? address : null,
    booking_date: slot?.date ?? null,
    // A slot needs both ends; a lone start time goes in the notes instead.
    booking_start: slot?.start && slot.end ? slot.start : null,
    booking_end: slot?.start && slot.end ? slot.end : null,
    // Without a reference, the original email's id still stops the same
    // auto-forwarded email being added twice.
    external_ref: ref ?? (e.messageId ? `msg:${e.messageId.slice(0, 190)}` : null),
    booking_ref: findBookingId(`${e.html}\n${e.text}`),
  };
}

/** "Hi Naeem, your court booking has been cancelled". A confirmation's
 *  "Cancellation Policy" and "Cancellation deadline" lines don't count. */
export function isCancellation(subject: string, ls: string[]): boolean {
  const s = subject.replace(/^((fwd?|fw|re):\s*)+/i, "");
  const said = /\b(booking|reservation)\s+(has been\s+|was\s+|is\s+)?(cancel+ed)\b|\b(has been|was) cancel+ed\b|\bcancel+ation confirm/i;
  if (said.test(s)) return true;
  // A hand-forwarded email keeps the original subject in its header.
  return ls.slice(0, 25).some((l) =>
    /^subject:/i.test(l) ? said.test(l) : /^hi\b.*cancel+ed\b/i.test(l) && said.test(l)
  );
}

/** Nettla (Padelstars' booking system) links each booking as
 *  app.nettla.co/bookings/<id>; a cancellation quotes that id. */
export function findBookingId(raw: string): string | null {
  return raw.match(/app\.nettla\.co\/bookings\/([A-Za-z0-9]{8,40})/)?.[1] ?? null;
}

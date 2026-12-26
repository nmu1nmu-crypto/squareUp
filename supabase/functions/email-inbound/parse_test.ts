// deno test supabase/functions/email-inbound/parse_test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { parseEmail } from "./parse.ts";

const sent = new Date("2026-12-18T09:12:00Z");

// The Padelstars confirmation, as its HTML lays it out.
const padelstarsHtml = `
<html><head><style>p{color:#333}</style></head><body>
<table><tr><td><h1>Hi Naeem, you're booked in!</h1>
<p><b>Your court is booked!</b></p>
<p>To keep the good times rolling for everyone, <b>here are some tips:</b></p>
<ul><li>Please arrive 15 minutes before your session for parking and to buy any balls, drinks, etc.</li>
<li>Start and finish on time so everyone gets a full game.</li></ul>
<p><b>Play happy.</b></p><p>The Padelstars Team</p>
<table><tr><td>
<div><b>Court Booking</b></div>
<div><a href="#">Sun 27 Dec, 17:00 - 19:00</a></div>
<div>Padelstars, Chigwell</div>
<div>Court 2 - Alex Martin</div>
<div>Reference: RZoC2K1UXkfmNXHu81L1</div>
</td><td><img src="logo.png"></td></tr></table>
<table><tr><td><a>Manage</a></td><td><a>Add to Calendar</a></td></tr></table>
<h3>Payment</h3>
<table>
<tr><td>Court booking</td><td>&pound;91.20</td></tr>
<tr><td><b>Total</b></td><td><b>&pound;91.20</b></td></tr>
</table>
<p>Paid with Apple Pay</p>
<h3>Useful links</h3><p>Join the WhatsApp community</p>
<h3>Location</h3>
<p><a href="#">Roding Sports Centre, Chigwell, IG7 5AB, United Kingdom</a></p>
<p>+44 7458 069493 | chigwell@padelstars.co.uk</p>
</td></tr></table></body></html>`;

Deno.test("Padelstars booking, auto-forwarded by a Gmail filter", () => {
  const p = parseEmail({
    fromName: "Chigwell Padelstars",
    fromEmail: "chigwell@padelstars.co.uk",
    subject: "Court booking confirmed",
    text: "",
    html: padelstarsHtml,
    date: sent,
    messageId: "<abc@padelstars>",
  });
  assertEquals(p, {
    kind: "booking",
    description: "Padel booking – Court 2",
    notes: "Added from a forwarded email from Chigwell Padelstars.\nReference: RZoC2K1UXkfmNXHu81L1",
    category_id: "padel",
    currency: "GBP",
    amount_minor: 9120,
    expense_date: "2026-12-18",
    venue_name: "Padelstars, Chigwell",
    venue_address: "Roding Sports Centre, Chigwell, IG7 5AB, United Kingdom",
    booking_date: "2026-12-27",
    booking_start: "17:00",
    booking_end: "19:00",
    external_ref: "RZoC2K1UXkfmNXHu81L1",
    booking_ref: null,
  });
});

Deno.test("the same email forwarded by hand from Gmail", () => {
  const p = parseEmail({
    fromName: "Naeem",
    fromEmail: "someone@gmail.com",
    subject: "Fwd: Court booking confirmed",
    text: `
---------- Forwarded message ---------
From: Chigwell Padelstars <chigwell@padelstars.co.uk>
Date: Fri, 18 Dec 2026 at 09:12
Subject: Court booking confirmed
To: <someone@gmail.com>

Hi Naeem, you're booked in!
Court Booking
Sun 27 Dec, 17:00 - 19:00
Padelstars, Chigwell
Court 2 - Alex Martin
Reference: RZoC2K1UXkfmNXHu81L1
Payment
Court booking £91.20
Total £91.20
`,
    html: "",
    date: new Date("2026-12-19T13:00:00Z"),
  });
  if (p.kind !== "booking") throw new Error(p.kind);
  assertEquals(p.amount_minor, 9120);
  assertEquals(p.booking_date, "2026-12-27");
  assertEquals([p.booking_start, p.booking_end], ["17:00", "19:00"]);
  assertEquals(p.venue_name, "Padelstars, Chigwell");
  assertEquals(p.external_ref, "RZoC2K1UXkfmNXHu81L1");
  assertEquals(p.notes?.startsWith("Added from a forwarded email from Chigwell Padelstars."), true);
});

Deno.test("a December email for a January game lands next year", () => {
  const p = parseEmail({
    fromName: "Club",
    fromEmail: "x@club.com",
    subject: "Booking confirmed",
    text: "Tennis court booking\nSat 3 Jan, 9am - 10am\nRiverside Club\nTotal: £24.00",
    html: "",
    date: new Date("2026-12-28T10:00:00Z"),
  });
  if (p.kind !== "booking") throw new Error(p.kind);
  assertEquals(p.booking_date, "2027-01-03");
  assertEquals([p.booking_start, p.booking_end], ["09:00", "10:00"]);
  assertEquals(p.description, "Tennis booking");
  assertEquals(p.venue_name, "Riverside Club");
});

Deno.test("euro amounts with a comma", () => {
  const p = parseEmail({
    fromName: "Playtomic",
    fromEmail: "no-reply@playtomic.io",
    subject: "Reservation confirmed",
    text: "Padel reservation\n12/01/2027 18:30 - 20:00\nClub Padel Madrid\nBooking ID: 8F3K29\nTotal 48,00 €",
    html: "",
    date: sent,
  });
  if (p.kind !== "booking") throw new Error(p.kind);
  assertEquals([p.currency, p.amount_minor], ["EUR", 4800]);
  assertEquals(p.booking_date, "2027-01-12");
  assertEquals(p.external_ref, "8F3K29");
});

Deno.test("Gmail's forwarding confirmation email", () => {
  const p = parseEmail({
    fromName: "Gmail Team",
    fromEmail: "forwarding-noreply@google.com",
    subject: "(#123456789) Gmail Forwarding Confirmation - Receive Mail from someone@gmail.com",
    text: `someone@gmail.com has requested to automatically forward mail to your email
address abc+k7m2q9xw4p@inbound.postmarkapp.com.
Confirmation code: 123456789

To allow someone@gmail.com to automatically forward mail to your address,
please click the link below to confirm the request:

https://mail-settings.google.com/mail/vf-%5BANGjdJ8%5D-abc?x=1&amp;y=2
`,
    html: "",
    date: sent,
  });
  assertEquals(p, {
    kind: "gmail_code",
    gmail_code: "123456789",
    gmail_link: "https://mail-settings.google.com/mail/vf-%5BANGjdJ8%5D-abc?x=1&y=2",
  });
});

Deno.test("an email with no price is unreadable", () => {
  const p = parseEmail({
    fromName: "Friend",
    fromEmail: "a@b.com",
    subject: "See you Sunday",
    text: "Court 2 at 5pm, bring balls",
    html: "",
    date: sent,
  });
  assertEquals(p.kind, "unreadable");
});

// Padelstars' real cancellation email (Nettla), as Gmail's plain text shows it.
const cancelText = `Hi Naeem, your court booking has been cancelled

Court Booking

Sun 27 Dec, 10:30 - 12:30

Padelstars, Chigwell

Court 1 - Raven's Budgens

Reference: S51QveS8KCYBrzkYhDic

Refund

You will be refunded 100% of your original purchase (minus the Technology Fee) to your club wallet

Location

Roding Sports Centre, Chigwell, IG7 5AB, United Kingdom`;

Deno.test("Padelstars cancellation", () => {
  const p = parseEmail({
    fromName: "Padelstars, Chigwell",
    fromEmail: "no-reply@nettla.co",
    subject: "Court booking cancelled",
    text: cancelText,
    html: "",
    date: sent,
  });
  assertEquals(p, {
    kind: "cancellation",
    external_ref: "S51QveS8KCYBrzkYhDic",
    booking_date: "2026-12-27",
    booking_start: "10:30",
    booking_end: "12:30",
    venue_name: "Padelstars, Chigwell",
  });
});

Deno.test("a cancellation forwarded by hand", () => {
  const p = parseEmail({
    fromName: "Naeem",
    fromEmail: "someone@gmail.com",
    subject: "Fwd: Court booking cancelled",
    text: `---------- Forwarded message ---------
From: Padelstars, Chigwell <no-reply@nettla.co>
Date: Fri, Dec 18, 2026 at 12:55 PM
Subject: Court booking cancelled
To: <someone@gmail.com>

${cancelText}`,
    html: "",
    date: sent,
  });
  assertEquals(p.kind, "cancellation");
});

Deno.test("a confirmation keeps Nettla's booking id for cancelling later", () => {
  const p = parseEmail({
    fromName: "Padelstars, Chigwell",
    fromEmail: "no-reply@nettla.co",
    subject: "Court booking confirmed",
    text: `Hi Naeem, you're booked in!
Court Booking
Sun 27 Dec, 10:30 - 12:30
Padelstars, Chigwell
Court 1 - Raven's Budgens
Reference: 5gtxbKDFYHKlzHplNTpR
Manage https://app.nettla.co/bookings/S51QveS8KCYBrzkYhDic
Total
£91.20
Club Cancellation Policy
Cancellation deadline: 24 hours before`,
    html: "",
    date: sent,
  });
  if (p.kind !== "booking") throw new Error(p.kind);
  assertEquals(p.external_ref, "5gtxbKDFYHKlzHplNTpR");
  assertEquals(p.booking_ref, "S51QveS8KCYBrzkYhDic");
});

Deno.test("a newsletter from the same sender is not a booking", () => {
  const p = parseEmail({
    fromName: "Padelstars Chigwell",
    fromEmail: "no-reply@nettla.co",
    subject: "Elite Spanish Coach -  Spaces filling fast!",
    text: `October Coaching Sessions with Coach Angel! With our Friday morning
session already fully booked, there are still a limited number of spaces.
Only £25 per player.`,
    html: "",
    date: sent,
  });
  assertEquals(p.kind, "unreadable");
});

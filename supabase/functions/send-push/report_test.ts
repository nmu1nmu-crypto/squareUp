import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { type Report, reportEmail } from "./report.ts";

const base: Report = {
  id: "r1",
  kind: "expense",
  reason: "scam",
  details: "Not a real booking <b>",
  reporter_id: "u1",
  reported_user_id: "u2",
  group_id: "g1",
  target_id: "e1",
  snapshot: {
    description: "Hotel",
    amount_minor: 12050,
    currency: "GBP",
    added_by: "Tom",
    group_name: "Greece",
    receipts: 0,
  },
  created_at: "2026-12-22T14:00:00Z",
};

Deno.test("report email says what, why and who", () => {
  const m = reportEmail(base, { name: "Ann", email: "ann@example.com" });
  assertEquals(m.subject, "Report: Scam or fraud (expense)");
  assertStringIncludes(m.text, "Reported: expense: Hotel");
  assertStringIncludes(m.text, "Amount: £120.50");
  assertStringIncludes(m.text, "Reported by: Ann, ann@example.com");
  assertEquals(m.replyTo, "ann@example.com");
  assert(!m.text.includes("Receipt photos"));
});

Deno.test("what people type is escaped in the HTML", () => {
  const m = reportEmail(base, { name: "Ann", email: null });
  assertStringIncludes(m.html, "Not a real booking &lt;b&gt;");
  assert(!m.html.includes("booking <b>"));
});

Deno.test("a report outlives the account that made it", () => {
  const m = reportEmail(
    { ...base, kind: "person", details: null, snapshot: { name: "Tom" } },
    { name: null, email: null },
  );
  assertStringIncludes(m.text, "Reported by: Account deleted");
  assertStringIncludes(m.text, "What they said: Nothing added");
  assertEquals(m.replyTo, null);
});

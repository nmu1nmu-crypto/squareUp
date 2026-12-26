// deno test supabase/functions/send-push/notices_test.ts
import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  reminderNotice,
  type ReminderRow,
  type SettleDetails,
  settlementNotice,
  simplifyDebts,
} from "./notices.ts";

const ann = { name: "Ann", user_id: "u-ann" };
const ben = { name: "Ben", user_id: "u-ben" };
const cat = { name: "Cat", user_id: "u-cat" };

const simplified: SettleDetails = {
  from: cat,
  to: ann,
  amount: { minor: 3000, currency: "GBP", text: "£30.00" },
  method: "Cash",
  simplified: true,
  legs: [{
    group_id: "g1",
    group_name: "Padel",
    from: cat,
    to: ann,
    suggested: { minor: 3000, currency: "GBP", text: "£30.00" },
    recorded: [{ minor: 3000, currency: "GBP", text: "£30.00", from: cat, to: ann }],
    how: [
      "Ann: paid £60.00, share £30.00 → is owed £30.00",
      "Ben: paid £60.00, share £60.00 → square",
      "Cat: paid £0.00, share £30.00 → owes £30.00",
    ],
    plan: ["Cat pays Ann £30.00"],
  }],
};

Deno.test("the payee hears who paid them, how much and how", () => {
  const n = settlementNotice(simplified, "u-ann");
  assertEquals(n.title, "Settled up · Padel");
  assertStringIncludes(n.body, "Cat paid you £30.00 (cash) in Padel.");
  assertStringIncludes(n.body, "Simplify payments");
  assertStringIncludes(n.text, "How it was worked out:");
  assertStringIncludes(n.text, "Ben: paid £60.00, share £60.00 → square");
  assertStringIncludes(n.html, "Cat: paid £0.00");
  assertEquals(n.groupId, "g1");
});

Deno.test("someone the payment went around is told why", () => {
  const n = settlementNotice(simplified, "u-ben");
  assertStringIncludes(n.body, "Cat paid Ann £30.00");
  assertStringIncludes(n.body, "You come out square in Padel");
});

Deno.test("across groups lists each group and says only the net moved", () => {
  const d: SettleDetails = {
    from: ann,
    to: ben,
    amount: { minor: 733, currency: "GBP", text: "£7.33" },
    simplified: true,
    across_groups: true,
    legs: [
      {
        group_id: "g1",
        group_name: "Greece Trip",
        from: ben,
        to: ann,
        suggested: { minor: 1467, currency: "GBP", text: "£14.67" },
        recorded: [{ minor: 1712, currency: "EUR", text: "€17.12", from: ben, to: ann }],
      },
      {
        group_id: "g2",
        group_name: "Golf Weekend",
        from: ann,
        to: ben,
        suggested: { minor: 2200, currency: "GBP", text: "£22.00" },
      },
    ],
  };
  const n = settlementNotice(d, "u-ben");
  assertEquals(n.title, "Settled up across 2 groups");
  assertStringIncludes(n.body, "Ann paid you £7.33, settling up across 2 groups.");
  assertStringIncludes(n.body, "Greece Trip: You owed Ann £14.67");
  assertStringIncludes(n.body, "Golf Weekend: Ann owed you £22.00");
  assertStringIncludes(n.text, "Saved in the group: You → Ann €17.12");
  assertStringIncludes(n.text, "only the difference changed hands");
});

Deno.test("names in the email are escaped", () => {
  const d = structuredClone(simplified);
  d.legs![0].group_name = "<b>Pub</b>";
  assert(!settlementNotice(d, "u-ann").html.includes("<b>Pub"));
});

Deno.test("simplify matches the app", () => {
  const t = simplifyDebts(new Map([["ann", 3000], ["ben", 0], ["cat", -3000]]));
  assertEquals(t, [{ from: "cat", to: "ann", amount: 3000 }]);
  const many = simplifyDebts(
    new Map([["a", 5000], ["b", -2000], ["c", -2000], ["d", -1000]]),
  );
  assertEquals(many.reduce((s, x) => s + x.amount, 0), 5000);
  assertEquals(many.length, 3);
});

Deno.test("reminder: who owes asks to settle, who is owed hears about it", () => {
  const rows = [
    { member_id: "m-ann", user_id: "u-ann", name: "Ann", currency: "EUR", balance_minor: 4667 },
    { member_id: "m-ben", user_id: "u-ben", name: "Ben", currency: "EUR", balance_minor: -4667 },
    { member_id: "m-pete", user_id: null, name: "Pete", currency: "GBP", balance_minor: -1000 },
    { member_id: "m-ann", user_id: "u-ann", name: "Ann", currency: "GBP", balance_minor: 1000 },
  ];
  const ben_ = reminderNotice("g", "Greece Trip", "2026-12-18", rows, "u-ben")!;
  assertEquals(ben_.title, "Time to settle up · Greece Trip");
  assertStringIncludes(ben_.body, "Greece Trip ended on Friday 18 December.");
  assertStringIncludes(ben_.body, "You owe Ann €46.67.");
  const ann_ = reminderNotice("g", "Greece Trip", "2026-12-18", rows, "u-ann")!;
  assertStringIncludes(ann_.body, "Ben owes you €46.67 and Pete owes you £10.00.");
  assertStringIncludes(ann_.body, "We've sent them a reminder too.");
  assertEquals(
    reminderNotice("g", "Greece Trip", "2026-12-18", rows, "u-dan"),
    null,
  );
});

Deno.test("a couple who settle together: both are told, as you & partner", () => {
  const couple = { name: "Cat & Ben", user_id: null, people: [cat, ben] };
  const d = structuredClone(simplified);
  d.from = couple;
  d.legs![0].from = couple;
  const b = settlementNotice(d, "u-ben");
  assertStringIncludes(b.body, "You & Cat paid Ann £30.00 (cash) in Padel.");
  assertStringIncludes(b.body, "the fewest payments");
  assertStringIncludes(b.html, "You paid");
  assertStringIncludes(
    settlementNotice(d, "u-ann").body,
    "Cat & Ben paid you £30.00",
  );
});

Deno.test("reminder: a couple's balances are added together", () => {
  const row = (id: string, balance: number, couple: string | null) => ({
    member_id: `m-${id}`,
    user_id: `u-${id}`,
    name: id[0].toUpperCase() + id.slice(1),
    currency: "GBP",
    balance_minor: balance,
    couple_id: couple,
  });
  const rows = [
    row("ann", 9000, null),
    row("sam", -10000, "c1"),
    row("alex", 1000, "c1"),
  ];
  const remind = (r: ReminderRow[], who: string) =>
    reminderNotice("g", "Lakes", "2026-12-18", r, who);
  assertStringIncludes(remind(rows, "u-sam")!.body, "You & Alex owe Ann £90.00.");
  assertStringIncludes(remind(rows, "u-alex")!.body, "You & Sam owe Ann £90.00.");
  assertStringIncludes(remind(rows, "u-ann")!.body, "Sam & Alex owe you £90.00.");
  // Nothing of their own to settle, but still half of the couple.
  const zero = [
    row("ann", 9000, null),
    row("sam", -9000, "c1"),
    { ...row("alex", 0, "c1"), currency: null },
  ];
  assertStringIncludes(remind(zero, "u-alex")!.body, "You & Sam owe Ann £90.00.");
  // Square together: nothing to say.
  assertEquals(
    remind([row("sam", -1000, "c1"), row("alex", 1000, "c1")], "u-sam"),
    null,
  );
});

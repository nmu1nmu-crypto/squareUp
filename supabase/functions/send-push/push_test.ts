import { assertEquals } from "jsr:@std/assert@1";
import { apnsPayload, fcmMessage } from "./push.ts";

const push = {
  title: "Padel",
  body: "Sam added Balls (£12.50)",
  badge: 3,
  groupId: "g-1",
  kind: "expense_added",
};

Deno.test("Android push carries the same tap data as the iPhone one", () => {
  const m = fcmMessage("tok", push).message;
  assertEquals(m.token, "tok");
  assertEquals(m.notification, { title: "Padel", body: push.body });
  assertEquals(m.data, { kind: "expense_added", group_id: "g-1" });
  assertEquals(m.android.notification.channel_id, "activity");
  assertEquals(m.android.notification.notification_count, 3);
  const a = apnsPayload(push);
  assertEquals(a.group_id, m.data.group_id);
  assertEquals(a.kind, m.data.kind);
  assertEquals(a.aps.badge, 3);
});

Deno.test("a push with no group sends no group_id", () => {
  const m = fcmMessage("tok", { ...push, groupId: null }).message;
  assertEquals(m.data, { kind: "expense_added" });
});

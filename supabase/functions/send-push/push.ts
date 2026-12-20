// The notification each phone platform gets. Kept apart from index.ts so
// it can be tested without starting the server.

/** What one phone notification says, whichever platform it goes to. */
export type Push = {
  title: string;
  body: string;
  badge: number;
  groupId: string | null;
  kind: string;
};

/** For an iPhone: group name as the title, "Sam added Balls (£12.50)". */
export function apnsPayload(p: Push) {
  return {
    aps: {
      alert: { title: p.title, body: p.body },
      badge: p.badge,
      sound: "default",
      "thread-id": p.groupId ?? p.kind,
    },
    group_id: p.groupId,
    kind: p.kind,
  };
}

/**
 * For an Android phone (FCM HTTP v1). The data keys match the iPhone's, so
 * a tap opens the same group. Data values must be strings.
 */
export function fcmMessage(token: string, p: Push) {
  const data: Record<string, string> = { kind: p.kind };
  if (p.groupId) data.group_id = p.groupId;
  return {
    message: {
      token,
      notification: { title: p.title, body: p.body },
      data,
      android: {
        priority: "HIGH",
        notification: {
          // Made by the app (MainActivity / PushPlugin.kt).
          channel_id: "activity",
          icon: "ic_notification",
          color: "#065F46",
          notification_count: p.badge,
          tag: p.groupId ?? p.kind,
        },
      },
    },
  };
}

// Disconnects squareUp365 from a person's Apple Account, just before the app
// deletes their squareUp365 account. Apple requires this of apps that offer
// Sign in with Apple.
//
// Called by the signed-in app with {"code": "..."}: the one-time
// authorization code from Apple's sheet. Answers {"revoked": true}, or
// {"revoked": false} when Apple couldn't be told; the app deletes the
// account either way. No Apple token is stored or logged.
//
// Secrets (Supabase > Edge Functions > Secrets):
//   APPLE_SIGNIN_KEY_ID       10-character Key ID of a key with "Sign in
//                             with Apple" ticked
//   APPLE_SIGNIN_PRIVATE_KEY  contents of that key's .p8 file
//   APPLE_TEAM_ID             optional, defaults to APNS_TEAM_ID
//   APPLE_BUNDLE_ID           optional, defaults to app.squareup.split
// See supabase/README.md "Sign in with Apple: disconnecting".

import { createClient } from "jsr:@supabase/supabase-js@2";
import { revokeApple, type RevokeResult } from "./apple.ts";

Deno.serve(async (req) => {
  const db = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const jwt = req.headers.get("authorization")?.replace(/^Bearer /i, "");
  const { data } = jwt ? await db.auth.getUser(jwt) : { data: { user: null } };
  if (!data.user) return new Response("Not signed in", { status: 401 });

  const body = await req.json().catch(() => null);
  if (typeof body?.code !== "string" || !body.code) {
    return new Response("Expected {code}", { status: 400 });
  }

  const result = await revoke(
    body.code,
    data.user.identities?.find((i) => i.provider === "apple")
      ?.identity_data?.sub,
  );
  if (!result.revoked) console.error("Apple not disconnected:", result.reason);
  return Response.json({ revoked: result.revoked });
});

async function revoke(
  code: string,
  appleUserId: string | undefined,
): Promise<RevokeResult> {
  if (!appleUserId) return { revoked: false, reason: "no Apple sign-in" };
  const keyId = Deno.env.get("APPLE_SIGNIN_KEY_ID")?.trim();
  const privateKey = Deno.env.get("APPLE_SIGNIN_PRIVATE_KEY");
  const teamId = (Deno.env.get("APPLE_TEAM_ID") ?? Deno.env.get("APNS_TEAM_ID"))
    ?.trim();
  if (!keyId || !privateKey || !teamId) {
    return { revoked: false, reason: "secrets not set" };
  }
  const clientId = Deno.env.get("APPLE_BUNDLE_ID") ?? "app.squareup.split";
  try {
    return await revokeApple(
      { keyId, privateKey, teamId, clientId },
      code,
      appleUserId,
    );
  } catch (e) {
    return { revoked: false, reason: String(e) };
  }
}

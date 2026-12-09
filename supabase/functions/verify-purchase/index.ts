// Called by the app right after a Google Play purchase (and on "Restore purchases").
// Body: { productId, purchaseToken }. The app never decides Premium itself: Google Play is asked here,
// the purchase is stored against the parent's family, and the family's plan is recomputed.
import { admin, save, verify } from "../_shared/play.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ ok: false, error: "METHOD" }, 405);
  const db = admin();
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: who } = await db.auth.getUser(jwt);
  const user = who?.user;
  if (!user || user.is_anonymous) return reply({ ok: false, error: "FORBIDDEN" }, 401);

  const { data: member } = await db.from("family_members").select("family_id").eq("user_id", user.id).maybeSingle();
  if (!member) return reply({ ok: false, error: "NO_FAMILY" }, 403);

  let body: { productId?: string; purchaseToken?: string };
  try { body = await req.json(); } catch { return reply({ ok: false, error: "INVALID_INPUT" }, 400); }
  if (!body.productId || !body.purchaseToken) return reply({ ok: false, error: "INVALID_INPUT" }, 400);

  try {
    const v = await verify(body.productId, body.purchaseToken);
    // The app sets the family id as Google's obfuscated account id; a token bought for another family is refused.
    if (v.familyId && v.familyId !== member.family_id) return reply({ ok: false, error: "TOKEN_IN_USE" }, 409);
    await save(member.family_id, user.id, body.purchaseToken, v);
    return reply({ ok: true, state: v.state, expires_at: v.expiresAt, kind: v.kind });
  } catch (e) {
    const msg = String((e as Error).message ?? e);
    console.error("verify-purchase", msg);
    const code = msg.includes("TOKEN_IN_USE") ? "TOKEN_IN_USE" : msg.includes("UNKNOWN_PRODUCT") ? "UNKNOWN_PRODUCT" : "VERIFY_FAILED";
    return reply({ ok: false, error: code }, 400);
  }
});

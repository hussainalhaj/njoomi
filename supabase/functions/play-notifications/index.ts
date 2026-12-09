// Google Play Real-time developer notifications (renewals, cancellations, refunds), pushed by Google Cloud Pub/Sub.
// Push endpoint: https://<project>.supabase.co/functions/v1/play-notifications?secret=<PLAY_RTDN_SECRET>
// Deploy with --no-verify-jwt (Pub/Sub does not send a Supabase login). Every notification is re-checked with
// Google Play, so a forged message cannot grant Premium.
import { admin, save, verify, SUBSCRIPTIONS, LIFETIME } from "../_shared/play.ts";

Deno.serve(async (req) => {
  const secret = Deno.env.get("PLAY_RTDN_SECRET");
  if (!secret || new URL(req.url).searchParams.get("secret") !== secret) return new Response("forbidden", { status: 403 });
  let n: Record<string, any> = {};
  try {
    const msg = (await req.json()).message;
    n = JSON.parse(atob(msg?.data ?? "") || "{}");
  } catch {
    return new Response("bad request", { status: 400 });
  }
  const sub = n.subscriptionNotification, one = n.oneTimeProductNotification, voided = n.voidedPurchaseNotification;
  const token: string | undefined = sub?.purchaseToken ?? one?.purchaseToken ?? voided?.purchaseToken;
  if (!token) return new Response("ok");   // test notifications

  const db = admin();
  const { data: row } = await db.from("purchases").select("family_id, product_id").eq("purchase_token", token).maybeSingle();
  try {
    if (voided) {
      // Refunded or charged back: Premium from this purchase ends now.
      if (row) {
        await db.from("purchases").update({ state: "revoked", expires_at: new Date().toISOString(), updated_at: new Date().toISOString() })
          .eq("purchase_token", token);
        await db.rpc("billing_refresh_plan", { p_family: row.family_id });
      }
      return new Response("ok");
    }
    const productId: string = sub?.subscriptionId ?? one?.sku ?? row?.product_id;
    if (![...SUBSCRIPTIONS, ...LIFETIME].includes(productId)) return new Response("ok");
    const v = await verify(productId, token);
    const familyId = row?.family_id ?? v.familyId;
    if (familyId) await save(familyId, null, token, v);
    return new Response("ok");
  } catch (e) {
    console.error("play-notifications", String(e));
    return new Response("retry", { status: 500 });   // Pub/Sub retries
  }
});

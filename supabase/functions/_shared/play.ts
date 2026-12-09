// Google Play Developer API helpers shared by verify-purchase and play-notifications.
// Needs the secret GOOGLE_PLAY_SERVICE_ACCOUNT: the JSON key of a Google Cloud service account that has
// "View financial data" and "Manage orders and subscriptions" permission in Play Console > Users and permissions.
import { createClient } from "npm:@supabase/supabase-js@2";

export const PACKAGE = Deno.env.get("PLAY_PACKAGE_NAME") ?? "com.njoomi.family";
export const SUBSCRIPTIONS = ["njoomi_premium_monthly", "njoomi_premium_yearly"];
export const LIFETIME = ["njoomi_premium_lifetime"];
const API = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE}/purchases`;

export const admin = () =>
  createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } });

const b64url = (data: ArrayBuffer | string) =>
  btoa(typeof data === "string" ? data : String.fromCharCode(...new Uint8Array(data)))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

let cached: { token: string; exp: number } | null = null;

async function googleToken(): Promise<string> {
  if (cached && cached.exp > Date.now() + 60_000) return cached.token;
  const sa = JSON.parse(Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT") ?? "{}");
  if (!sa.client_email || !sa.private_key) throw new Error("GOOGLE_PLAY_SERVICE_ACCOUNT is not set");
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email, scope: "https://www.googleapis.com/auth/androidpublisher",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`));
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${header}.${claims}.${b64url(sig)}`,
    }),
  });
  const j = await res.json();
  if (!res.ok) throw new Error(`google token: ${JSON.stringify(j)}`);
  cached = { token: j.access_token, exp: Date.now() + j.expires_in * 1000 };
  return cached.token;
}

async function play(path: string, method = "GET"): Promise<Record<string, any>> {
  const res = await fetch(`${API}/${path}`, {
    method, headers: { Authorization: `Bearer ${await googleToken()}`, "Content-Type": "application/json" },
    body: method === "POST" ? "{}" : undefined,
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`play ${res.status}: ${text}`);
  return text ? JSON.parse(text) : {};
}

export type Verified = {
  kind: "subscription" | "lifetime";
  productId: string;
  state: string;             // active | grace | on_hold | paused | canceled | expired | purchased | pending | revoked
  expiresAt: string | null;
  autoRenewing: boolean | null;
  orderId: string | null;
  familyId: string | null;   // obfuscatedExternalAccountId set by the app at checkout
  raw: Record<string, unknown>;
};

const SUB_STATE: Record<string, string> = {
  SUBSCRIPTION_STATE_ACTIVE: "active", SUBSCRIPTION_STATE_IN_GRACE_PERIOD: "grace",
  SUBSCRIPTION_STATE_ON_HOLD: "on_hold", SUBSCRIPTION_STATE_PAUSED: "paused",
  SUBSCRIPTION_STATE_CANCELED: "canceled", SUBSCRIPTION_STATE_EXPIRED: "expired",
  SUBSCRIPTION_STATE_PENDING: "pending",
};

/** Asks Google Play for the truth about a purchase token, and acknowledges it if needed. */
export async function verify(productId: string, token: string): Promise<Verified> {
  const enc = encodeURIComponent(token);
  if (SUBSCRIPTIONS.includes(productId)) {
    const r = await play(`subscriptionsv2/tokens/${enc}`);
    const line = (r.lineItems ?? []).find((l: any) => l.productId === productId) ?? (r.lineItems ?? [])[0] ?? {};
    const state = SUB_STATE[r.subscriptionState] ?? "unknown";
    // Canceled subscriptions stay Premium until the end of the paid period; on hold / paused do not.
    const paid = ["active", "grace", "canceled"].includes(state);
    if (r.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING" && paid) {
      await play(`subscriptions/${productId}/tokens/${enc}:acknowledge`, "POST").catch(() => {});
    }
    return {
      kind: "subscription", productId: line.productId ?? productId, state,
      expiresAt: paid ? (line.expiryTime ?? null) : new Date().toISOString(),
      autoRenewing: line.autoRenewingPlan?.autoRenewEnabled ?? null,
      orderId: r.latestOrderId ?? null,
      familyId: r.externalAccountIdentifiers?.obfuscatedExternalAccountId ?? null, raw: r,
    };
  }
  if (LIFETIME.includes(productId)) {
    const r = await play(`products/${productId}/tokens/${enc}`);
    const state = r.purchaseState === 0 ? "purchased" : r.purchaseState === 2 ? "pending" : "canceled";
    if (state === "purchased" && r.acknowledgementState === 0) {
      await play(`products/${productId}/tokens/${enc}:acknowledge`, "POST").catch(() => {});
    }
    return {
      kind: "lifetime", productId, state, expiresAt: null, autoRenewing: null, orderId: r.orderId ?? null,
      familyId: r.obfuscatedExternalAccountId ?? null, raw: r,
    };
  }
  throw new Error("UNKNOWN_PRODUCT");
}

/** Saves the verified purchase for the family and recomputes the family's plan. */
export async function save(familyId: string, userId: string | null, token: string, v: Verified) {
  const db = admin();
  const { data: existing } = await db.from("purchases").select("family_id").eq("purchase_token", token).maybeSingle();
  if (existing && existing.family_id !== familyId) throw new Error("TOKEN_IN_USE");
  const row = {
    family_id: familyId, product_id: v.productId, kind: v.kind, purchase_token: token, order_id: v.orderId,
    state: v.state, expires_at: v.expiresAt, auto_renewing: v.autoRenewing, raw: v.raw,
    updated_at: new Date().toISOString(), ...(userId ? { user_id: userId } : {}),
  };
  const { error } = await db.from("purchases").upsert(row, { onConflict: "purchase_token" });
  if (error) throw new Error(`save: ${error.message}`);
  const { error: e2 } = await db.rpc("billing_refresh_plan", { p_family: familyId });
  if (e2) throw new Error(`refresh: ${e2.message}`);
}

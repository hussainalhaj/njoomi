// Invites another parent to the caller's family by email.
// 1. Stores the invite as the signed-in caller (create_parent_email_invite checks they are a parent).
// 2. Emails the invited address: an invitation for a new account, or a sign-in link for an existing one.
// The service-role key is provided by Supabase to the function at runtime; it is never in the app.
import { createClient } from "npm:@supabase/supabase-js@2";

const APP_URL = "https://hussainalhaj.github.io/njoomi/";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ ok: false, error: "METHOD" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const authHeader = req.headers.get("Authorization") ?? "";

  let email = "";
  try {
    email = String((await req.json())?.email ?? "").trim().toLowerCase();
  } catch {
    return reply({ ok: false, error: "INVALID_EMAIL" });
  }

  // Store the invite as the caller, so the database checks who may invite.
  const asCaller = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });
  const { error: rpcError } = await asCaller.rpc("create_parent_email_invite", { p_email: email });
  if (rpcError) {
    const known = ["INVALID_EMAIL", "SELF_INVITE", "ALREADY_MEMBER", "RATE_LIMITED", "FORBIDDEN"];
    return reply({ ok: false, error: known.find((k) => rpcError.message.includes(k)) ?? "FAILED" });
  }

  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const invite = await admin.auth.admin.inviteUserByEmail(email, {
    redirectTo: APP_URL,
    data: { njoomi_invited: true },
  });
  if (!invite.error) return reply({ ok: true, sent: "invite" });

  // Already has an account: send a sign-in link instead. Signing in joins them to the family.
  const exists = invite.error.status === 422 || /already|registered|exists/i.test(invite.error.message);
  if (exists) {
    const otp = await admin.auth.signInWithOtp({ email, options: { shouldCreateUser: false, emailRedirectTo: APP_URL } });
    if (!otp.error) return reply({ ok: true, sent: "signin" });
    return reply({ ok: true, sent: "none", detail: otp.error.message });
  }
  // The invite is saved even when the email could not be sent (for example, mail not set up yet).
  return reply({ ok: true, sent: "none", detail: invite.error.message });
});

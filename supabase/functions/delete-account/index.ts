// Deletes a parent's account on the server, in one place (UAT NJM-003 / NJM-005).
//  - Owner: every stored photo of the family (all pages), then the family and all its rows,
//    then the paired child devices' temporary logins, then the owner's own login.
//    Nothing is deleted from the database until every photo is gone, so a failure leaves the family intact.
//  - Co-parent: leaves the family, then their own login is deleted. The family stays.
//  - Parent with no family: their login is deleted.
// The service-role key is provided by Supabase at runtime; it is never in the app.
import { createClient } from "npm:@supabase/supabase-js@2";

const BUCKET = "family-media";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const reply = (body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { headers: { ...cors, "Content-Type": "application/json" } });

type Storage = ReturnType<typeof createClient>["storage"];

// Every file path under a folder, walking sub-folders and all pages.
async function listAll(storage: Storage, prefix: string): Promise<string[]> {
  const out: string[] = [];
  const pageSize = 100;
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await storage.from(BUCKET).list(prefix, { limit: pageSize, offset });
    if (error) throw new Error(`list ${prefix}: ${error.message}`);
    for (const o of data ?? []) {
      const path = `${prefix}/${o.name}`;
      if (o.id === null) out.push(...(await listAll(storage, path)));   // a folder
      else out.push(path);
    }
    if (!data || data.length < pageSize) break;
  }
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ ok: false, error: "METHOD" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");

  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: who, error: whoError } = await admin.auth.getUser(jwt);
  const user = who?.user;
  if (whoError || !user || user.is_anonymous) return reply({ ok: false, error: "FORBIDDEN" });

  let confirmName = "";
  try {
    confirmName = String((await req.json())?.confirm_name ?? "").trim();
  } catch { /* no body */ }

  const asCaller = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });

  const { data: membership } = await admin.from("family_members")
    .select("family_id, role").eq("user_id", user.id).maybeSingle();

  try {
    if (membership?.role === "owner") {
      const fid = membership.family_id as string;
      const { data: fam } = await admin.from("families").select("name").eq("id", fid).single();
      if (!fam || fam.name.trim() !== confirmName) return reply({ ok: false, error: "CONFIRMATION_MISMATCH" });

      // 1. Photos. Stop before touching the database if any delete fails.
      const paths = await listAll(admin.storage, fid);
      for (let i = 0; i < paths.length; i += 100) {
        const { error } = await admin.storage.from(BUCKET).remove(paths.slice(i, i + 100));
        if (error) throw new Error(`remove photos: ${error.message}`);
      }
      const left = await listAll(admin.storage, fid);
      if (left.length > 0) throw new Error(`${left.length} photos could not be deleted`);

      // 2. The children's device logins (collected before the family rows disappear).
      const { data: devices } = await admin.from("child_devices").select("user_id").eq("family_id", fid);

      // 3. The family and every row under it (checks owner and name again on the server).
      const { error: famError } = await asCaller.rpc("delete_family", { p_confirm_name: confirmName });
      if (famError) throw new Error(`delete family: ${famError.message}`);

      for (const uid of new Set((devices ?? []).map((d) => d.user_id as string))) {
        const { data: still } = await admin.from("child_devices").select("id").eq("user_id", uid).limit(1);
        if (!still?.length) await admin.auth.admin.deleteUser(uid);   // only devices of no other family
      }
    } else if (membership) {
      const { error } = await asCaller.rpc("leave_family");
      if (error) throw new Error(`leave family: ${error.message}`);
    }

    // 4. The parent's own login.
    const { error: delError } = await admin.auth.admin.deleteUser(user.id);
    if (delError) throw new Error(`delete login: ${delError.message}`);
    return reply({ ok: true });
  } catch (e) {
    return reply({ ok: false, error: "FAILED", detail: String((e as Error).message ?? e) });
  }
});

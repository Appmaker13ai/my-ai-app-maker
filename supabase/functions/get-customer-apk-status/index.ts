import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS" };
function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } }); }
const validUuid = (value: unknown) => typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);
  try {
    const url = Deno.env.get("SUPABASE_URL"), apiKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY"), serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !apiKey || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);
    const userClient = createClient(url, apiKey, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false, autoRefreshToken: false } });
    const token = authHeader.slice("Bearer ".length);
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Invalid session" }, 401);
    const body = await req.json().catch(() => null), jobId = body?.job_id, appId = body?.app_id;
    if (!validUuid(jobId) && !validUuid(appId)) return json({ error: "A valid job_id or app_id is required" }, 400);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const base = () => admin.from("apk_build_jobs").select("id,app_id,status,apk_storage_path,created_at,updated_at,credits_charged,credits_refunded").eq("user_id", authData.user.id);
    let job: any = null;
    if (validUuid(jobId)) {
      const { data, error } = await base().eq("id", jobId).maybeSingle();
      if (error) return json({ error: "Unable to load APK build status" }, 500);
      job = data;
    } else {
      const { data, error } = await base().eq("app_id", appId).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (error) return json({ error: "Unable to load latest APK build" }, 500);
      job = data;
    }
    if (!job) return json({ status: "not_built", app_id: appId ?? null });
    let previousUrl: string | null = null;
    if (job.status !== "completed") {
      const { data: previous } = await base().eq("app_id", job.app_id).eq("status", "completed").not("apk_storage_path", "is", null).order("created_at", { ascending: false }).limit(1).maybeSingle();
      if (previous?.apk_storage_path) {
        const { data: previousSigned } = await admin.storage.from("customer-apps").createSignedUrl(previous.apk_storage_path, 300, { download: "appora-customer-app.apk" });
        previousUrl = previousSigned?.signedUrl ?? null;
      }
    }
    if (job.status !== "completed" || !job.apk_storage_path) {
      return json({ status: job.status, job_id: job.id, app_id: job.app_id, created_at: job.created_at, updated_at: job.updated_at, credits_charged: job.credits_charged, credits_refunded: job.credits_refunded, previous_apk_download_url: previousUrl });
    }
    const { data: signed, error: signError } = await admin.storage.from("customer-apps").createSignedUrl(job.apk_storage_path, 300, { download: "appora-customer-app.apk" });
    if (signError || !signed?.signedUrl) return json({ error: "Unable to create secure APK download" }, 500);
    return json({ status: "completed", job_id: job.id, app_id: job.app_id, download_url: signed.signedUrl, expires_in_seconds: 300, created_at: job.created_at, updated_at: job.updated_at });
  } catch (_error) { return json({ error: "Unexpected server error" }, 500); }
});
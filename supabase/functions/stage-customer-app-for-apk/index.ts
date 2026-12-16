import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const corsHeaders = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);
  try {
    const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY"), service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"), gh = Deno.env.get("GITHUB_TOKEN");
    if (!url || !anon || !service || !gh) return json({ error: "Server configuration unavailable" }, 500);
    const userClient = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: user, error: authError } = await userClient.auth.getUser(auth.slice(7));
    if (authError || !user.user) return json({ error: "Invalid session" }, 401);
    const body = await req.json().catch(() => null), appId = body?.app_id;
    if (typeof appId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(appId)) return json({ error: "Valid app_id required" }, 400);
    const admin = createClient(url, service, { auth: { persistSession: false } });
    const { data: app, error: appError } = await admin.from("user_apps").select("id,app_name,html_content").eq("id", appId).eq("user_id", user.user.id).maybeSingle();
    if (appError) return json({ error: "Unable to verify app ownership" }, 500);
    if (!app || typeof app.html_content !== "string" || app.html_content.length < 20) return json({ error: "App not found or HTML invalid" }, 404);
    const { data: entitlement, error: entError } = await admin.schema("appora_private").from("app_entitlements").select("id").eq("user_id", user.user.id).eq("app_id", appId).eq("entitlement_type", "app_download").eq("app_format", "apk").is("used_at", null).limit(1).maybeSingle();
    if (entError) return json({ error: "Unable to verify APK purchase" }, 500);
    if (!entitlement) return json({ error: "APK purchase required before building" }, 403);
    const storagePath = `${user.user.id}/${app.id}/index.html`;
    const { error: uploadError } = await admin.storage.from("customer-apps").upload(storagePath, new Blob([app.html_content], { type: "text/html;charset=utf-8" }), { contentType: "text/html; charset=utf-8", cacheControl: "300", upsert: true });
    if (uploadError) return json({ error: "Unable to stage app for APK build" }, 500);
    const { data: job, error: jobError } = await admin.from("apk_build_jobs").insert({ user_id: user.user.id, app_id: app.id, storage_path: storagePath, status: "queued" }).select("id").single();
    if (jobError || !job) return json({ error: "Unable to create APK build job" }, 500);
    const dispatch = await fetch("https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-apk-build-staging.yml/dispatches", { method: "POST", headers: { Authorization: `Bearer ${gh}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json" }, body: JSON.stringify({ ref: "staging/appora-staging", inputs: { job_id: job.id } }) });
    if (!dispatch.ok) {
      await admin.from("apk_build_jobs").update({ status: "failed", error_code: "workflow_dispatch_failed", updated_at: new Date().toISOString() }).eq("id", job.id);
      return json({ error: "Unable to start Staging APK build" }, 502);
    }
    return json({ status: "queued", job_id: job.id, app_id: app.id, app_name: app.app_name }, 202);
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});

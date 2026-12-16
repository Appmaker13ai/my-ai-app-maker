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
    const { data: app, error: appError } = await admin.from("user_apps").select("id,app_name,html_content,updated_at").eq("id", appId).eq("user_id", user.user.id).maybeSingle();
    if (appError) return json({ error: "Unable to verify app ownership" }, 500);
    if (!app || typeof app.html_content !== "string" || app.html_content.length < 20) return json({ error: "App not found or HTML invalid" }, 404);

    // A completed APK for this exact app revision is reusable at no extra cost.
    const { data: reusable, error: reuseError } = await admin.from("apk_build_jobs")
      .select("id,status,app_id").eq("user_id", user.user.id).eq("app_id", appId)
      .eq("app_updated_at", app.updated_at).in("status", ["queued", "building", "completed"])
      .order("created_at", { ascending: false }).limit(1).maybeSingle();
    if (reuseError) return json({ error: "Unable to check existing APK build" }, 500);
    if (reusable) return json({ status: reusable.status, job_id: reusable.id, app_id: app.id, app_name: app.app_name, reused: true }, 200);

    const jobId = crypto.randomUUID();
    const storagePath = `${user.user.id}/${app.id}/${jobId}/index.html`;
    const { error: uploadError } = await admin.storage.from("customer-apps").upload(
      storagePath,
      new Blob([app.html_content], { type: "text/html;charset=utf-8" }),
      { contentType: "text/html; charset=utf-8", cacheControl: "300", upsert: false }
    );
    if (uploadError) return json({ error: "Unable to stage app for APK build" }, 500);

    const { data: created, error: createError } = await admin.rpc("create_customer_apk_build_job", {
      p_job_id: jobId, p_user_id: user.user.id, p_app_id: app.id,
      p_storage_path: storagePath, p_app_updated_at: app.updated_at, p_credits: 100
    });
    if (createError || !created?.ok) {
      await admin.storage.from("customer-apps").remove([storagePath]);
      const insufficient = created?.reason === "insufficient_credits";
      return json({ error: insufficient ? "APK build ke liye 100 Credits chahiye." : "Unable to reserve APK build Credits", balance: created?.balance ?? null }, insufficient ? 402 : 500);
    }

    const dispatch = await fetch("https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-apk-build-staging.yml/dispatches", {
      method: "POST",
      headers: { Authorization: `Bearer ${gh}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json" },
      body: JSON.stringify({ ref: "staging/appora-staging", inputs: { job_id: jobId } })
    });
    if (!dispatch.ok) {
      await admin.rpc("fail_customer_apk_build_job", { p_job_id: jobId, p_error_code: "workflow_dispatch_failed" });
      await admin.storage.from("customer-apps").remove([storagePath]);
      return json({ error: "Unable to start APK build. 100 Credits refund kar diye gaye hain." }, 502);
    }
    return json({ status: "queued", job_id: jobId, app_id: app.id, app_name: app.app_name, credits_charged: 100, balance: created.balance }, 202);
  } catch (_e) { return json({ error: "Unexpected server error" }, 500); }
});
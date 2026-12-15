import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const apiKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const githubToken = Deno.env.get("GITHUB_TOKEN");
    if (!url || !apiKey || !serviceKey || !githubToken) {
      return json({ error: "Server configuration unavailable" }, 500);
    }

    const userClient = createClient(url, apiKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const token = authHeader.slice("Bearer ".length);
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Invalid session" }, 401);

    const body = await req.json().catch(() => null);
    const appId = body?.app_id;
    if (typeof appId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(appId)) {
      return json({ error: "A valid app_id is required" }, 400);
    }

    const { data: app, error: appError } = await userClient
      .from("user_apps")
      .select("id, app_name, html_content")
      .eq("id", appId)
      .eq("user_id", authData.user.id)
      .maybeSingle();

    if (appError) return json({ error: "Unable to verify app ownership" }, 500);
    if (!app) return json({ error: "App not found" }, 404);
    if (typeof app.html_content !== "string" || app.html_content.length < 20) {
      return json({ error: "App HTML is empty or invalid" }, 400);
    }

    const storagePath = `${authData.user.id}/${app.id}/index.html`;
    const html = new Blob([app.html_content], { type: "text/html;charset=utf-8" });
    const { error: uploadError } = await userClient.storage
      .from("customer-apps")
      .upload(storagePath, html, {
        contentType: "text/html; charset=utf-8",
        cacheControl: "300",
        upsert: true,
      });

    if (uploadError) return json({ error: "Unable to stage app for APK build" }, 500);

    const { data: job, error: jobError } = await admin
      .from("apk_build_jobs")
      .insert({
        user_id: authData.user.id,
        app_id: app.id,
        storage_path: storagePath,
        status: "queued",
      })
      .select("id")
      .single();

    if (jobError || !job) return json({ error: "Unable to create APK build job" }, 500);

    const dispatchResponse = await fetch(
      "https://api.github.com/repos/apporaai/appora-ai/actions/workflows/customer-apk-build.yml/dispatches",
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${githubToken}`,
          Accept: "application/vnd.github+json",
          "X-GitHub-Api-Version": "2022-11-28",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          ref: "feature/customer-app-apk",
          inputs: { job_id: job.id },
        }),
      },
    );

    if (!dispatchResponse.ok) {
      await admin.from("apk_build_jobs")
        .update({ status: "failed", error_code: "workflow_dispatch_failed", updated_at: new Date().toISOString() })
        .eq("id", job.id);
      return json({ error: "Unable to start secure APK build. Check GitHub token permissions." }, 502);
    }

    return json({
      status: "queued",
      job_id: job.id,
      app_id: app.id,
      app_name: app.app_name,
      message: "APK build has been queued. Customer download delivery will be enabled after private artifact upload is configured.",
    }, 202);
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

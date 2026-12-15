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

  try {
    const githubToken = req.headers.get("x-github-token");
    const runId = req.headers.get("x-github-run-id");
    if (!githubToken || !/^\d+$/.test(runId ?? "")) {
      return json({ error: "GitHub runner identity required" }, 401);
    }

    const runResponse = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, {
      headers: {
        Authorization: `Bearer ${githubToken}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
      },
    });
    if (!runResponse.ok) return json({ error: "Unable to verify GitHub workflow run" }, 403);
    const run = await runResponse.json();
    if (
      run.repository?.full_name !== "apporaai/appora-ai" ||
      run.event !== "workflow_dispatch" ||
      run.head_branch !== "feature/customer-app-apk" ||
      run.path !== ".github/workflows/customer-apk-build.yml"
    ) {
      return json({ error: "Untrusted workflow run" }, 403);
    }

    const body = await req.json().catch(() => null);
    const jobId = body?.job_id;
    if (typeof jobId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId)) {
      return json({ error: "Valid job_id required" }, 400);
    }

    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

    const { data: job, error: jobError } = await admin
      .from("apk_build_jobs")
      .select("id,user_id,app_id,storage_path,status")
      .eq("id", jobId)
      .eq("status", "queued")
      .maybeSingle();
    if (jobError) return json({ error: "Unable to load build job" }, 500);
    if (!job) return json({ error: "Build job unavailable or already claimed" }, 404);

    const { data: app, error: appError } = await admin
      .from("user_apps")
      .select("app_name,app_idea,icon_storage_path")
      .eq("id", job.app_id)
      .eq("user_id", job.user_id)
      .maybeSingle();
    if (appError || !app) return json({ error: "App ownership validation failed" }, 404);

    let iconUrl = "";
    if (app.icon_storage_path) {
      const { data: iconSigned, error: iconSignError } = await admin.storage
        .from("customer-apps")
        .createSignedUrl(app.icon_storage_path, 900);
      if (!iconSignError && iconSigned?.signedUrl) iconUrl = iconSigned.signedUrl;
    }

    const { data: signed, error: signError } = await admin.storage
      .from("customer-apps")
      .createSignedUrl(job.storage_path, 900);
    if (signError || !signed?.signedUrl) return json({ error: "Unable to access staged app" }, 500);

    const { data: claimed, error: claimError } = await admin
      .from("apk_build_jobs")
      .update({ status: "building", github_run_id: Number(runId), updated_at: new Date().toISOString() })
      .eq("id", job.id)
      .eq("status", "queued")
      .select("id")
      .maybeSingle();
    if (claimError || !claimed) return json({ error: "Build job was already claimed" }, 409);

    const safeName = String(app.app_name || "APPORA App").replace(/[^\p{L}\p{N} _-]/gu, "").trim().slice(0, 40) || "APPORA App";
    const packageSuffix = job.app_id.replace(/-/g, "").slice(0, 12);
    return json({
      job_id: job.id,
      app_id: job.app_id,
      app_name: safeName,
      app_idea: String(app.app_idea || "").slice(0, 2000),
      icon_url: iconUrl,
      package_name: `com.appora.customer.a${packageSuffix}`,
      html_url: signed.signedUrl,
      expires_in_seconds: 900,
    });
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

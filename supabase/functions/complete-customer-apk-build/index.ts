import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info, x-github-token, x-github-run-id",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function trustedRun(token: string, runId: string) {
  const response = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, {
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: "application/vnd.github+json",
      "X-GitHub-Api-Version": "2022-11-28",
    },
  });
  if (!response.ok) return false;
  const run = await response.json();
  return run.repository?.full_name === "apporaai/appora-ai" &&
    run.event === "workflow_dispatch" &&
    run.head_branch === "feature/customer-app-apk" &&
    run.path === ".github/workflows/customer-apk-build.yml";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const githubToken = req.headers.get("x-github-token");
    const runId = req.headers.get("x-github-run-id");
    if (!githubToken || !/^\\d+$/.test(runId ?? "")) {
      return json({ error: "Trusted GitHub runner required" }, 401);
    }
    if (!await trustedRun(githubToken, runId!)) {
      return json({ error: "Untrusted workflow run" }, 403);
    }

    const form = await req.formData();
    const jobId = form.get("job_id");
    const apk = form.get("apk");
    if (typeof jobId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId) ||
        !(apk instanceof File)) {
      return json({ error: "Valid job_id and APK file are required" }, 400);
    }
    if (apk.size < 1000 || apk.size > 50 * 1024 * 1024) {
      return json({ error: "APK size is outside the allowed range" }, 413);
    }
    const header = new Uint8Array(await apk.slice(0, 4).arrayBuffer());
    if (header[0] !== 0x50 || header[1] !== 0x4b || header[2] !== 0x03 || header[3] !== 0x04) {
      return json({ error: "Uploaded file is not a valid APK archive" }, 400);
    }

    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

    const { data: job, error: jobError } = await admin
      .from("apk_build_jobs")
      .select("id,user_id,app_id,status,github_run_id")
      .eq("id", jobId)
      .eq("status", "building")
      .eq("github_run_id", Number(runId))
      .maybeSingle();
    if (jobError) return json({ error: "Unable to validate build job" }, 500);
    if (!job) return json({ error: "Build job not found or runner mismatch" }, 404);

    const { data: app, error: appError } = await admin
      .from("user_apps")
      .select("id")
      .eq("id", job.app_id)
      .eq("user_id", job.user_id)
      .maybeSingle();
    if (appError || !app) return json({ error: "App ownership validation failed" }, 404);

    const apkPath = `${job.user_id}/${job.app_id}/${job.id}/app.apk`;
    const { error: uploadError } = await admin.storage
      .from("customer-apps")
      .upload(apkPath, apk, {
        contentType: "application/vnd.android.package-archive",
        cacheControl: "3600",
        upsert: false,
      });
    if (uploadError) return json({ error: "Unable to store customer APK" }, 500);

    const { data: updated, error: updateError } = await admin
      .from("apk_build_jobs")
      .update({
        status: "completed",
        apk_storage_path: apkPath,
        error_code: null,
        updated_at: new Date().toISOString(),
      })
      .eq("id", job.id)
      .eq("status", "building")
      .eq("github_run_id", Number(runId))
      .select("id")
      .maybeSingle();

    if (updateError || !updated) {
      await admin.storage.from("customer-apps").remove([apkPath]);
      return json({ error: "Unable to finalize APK build" }, 500);
    }
    return json({ status: "completed", job_id: job.id });
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

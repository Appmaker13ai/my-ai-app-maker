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

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const token = req.headers.get("x-github-token");
    const runId = req.headers.get("x-github-run-id");
    if (!token || !/^\\d+$/.test(runId ?? "")) return json({ error: "Trusted runner required" }, 401);
    const runResponse = await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${runId}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28" },
    });
    if (!runResponse.ok) return json({ error: "Unable to verify workflow run" }, 403);
    const run = await runResponse.json();
    if (run.repository?.full_name !== "apporaai/appora-ai" ||
        run.event !== "workflow_dispatch" ||
        run.head_branch !== "feature/customer-app-apk" ||
        run.path !== ".github/workflows/customer-apk-build.yml") {
      return json({ error: "Untrusted workflow run" }, 403);
    }
    const body = await req.json().catch(() => null);
    const jobId = body?.job_id;
    if (typeof jobId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId)) {
      return json({ error: "Valid job_id required" }, 400);
    }
    const url = Deno.env.get("SUPABASE_URL");
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return json({ error: "Server configuration unavailable" }, 500);
    const admin = createClient(url, key, { auth: { persistSession: false } });
    const { data, error } = await admin.from("apk_build_jobs")
      .update({ status: "failed", error_code: "github_workflow_failed", updated_at: new Date().toISOString() })
      .eq("id", jobId)
      .eq("status", "building")
      .eq("github_run_id", Number(runId))
      .select("id")
      .maybeSingle();
    if (error) return json({ error: "Unable to update build status" }, 500);
    return json({ status: data ? "failed" : "unchanged", job_id: jobId });
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

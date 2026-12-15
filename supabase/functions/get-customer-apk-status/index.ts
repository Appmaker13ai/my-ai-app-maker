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
    if (!url || !apiKey || !serviceKey) return json({ error: "Server configuration unavailable" }, 500);

    const userClient = createClient(url, apiKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const token = authHeader.slice("Bearer ".length);
    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) return json({ error: "Invalid session" }, 401);

    const body = await req.json().catch(() => null);
    const jobId = body?.job_id;
    if (typeof jobId !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(jobId)) {
      return json({ error: "A valid job_id is required" }, 400);
    }

    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { data: job, error: jobError } = await admin
      .from("apk_build_jobs")
      .select("id,app_id,status,apk_storage_path,created_at,updated_at")
      .eq("id", jobId)
      .eq("user_id", authData.user.id)
      .maybeSingle();
    if (jobError) return json({ error: "Unable to load APK build status" }, 500);
    if (!job) return json({ error: "Build job not found" }, 404);

    if (job.status !== "completed" || !job.apk_storage_path) {
      return json({
        status: job.status,
        job_id: job.id,
        created_at: job.created_at,
        updated_at: job.updated_at,
      });
    }

    const { data: signed, error: signError } = await admin.storage
      .from("customer-apps")
      .createSignedUrl(job.apk_storage_path, 300, { download: "appora-customer-app.apk" });
    if (signError || !signed?.signedUrl) return json({ error: "Unable to create secure APK download" }, 500);

    return json({
      status: "completed",
      job_id: job.id,
      download_url: signed.signedUrl,
      expires_in_seconds: 300,
      created_at: job.created_at,
      updated_at: job.updated_at,
    });
  } catch (_error) {
    return json({ error: "Unexpected server error" }, 500);
  }
});

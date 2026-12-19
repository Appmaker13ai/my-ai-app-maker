import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data, error } = await userClient.auth.getUser();
    if (error || !data.user) return json({ error: "Invalid or expired login" }, 401);

    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    const configured = Boolean(keyId && keySecret);
    const testMode = keyId.startsWith("rzp_test_");

    // Never return the key ID, key secret, or any secret-derived value beyond this boolean classification.
    return json({
      configured,
      test_mode: configured && testMode,
      live_key_detected: Boolean(keyId) && !testMode,
      message: !configured
        ? "Razorpay credentials are missing."
        : testMode
          ? "Razorpay Test Mode credentials are configured."
          : "A non-test Razorpay key is configured. Staging payment operations are blocked.",
    });
  } catch (_error) {
    return json({ error: "Unable to check Razorpay configuration" }, 500);
  }
});

import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const prices: Record<string, number> = {
  app_html: 4900, app_apk: 14900, edit_html: 1900, edit_apk: 4900,
  topup_mini: 900, topup_29: 2900, topup_49: 4900,
  topup_starter: 1900, topup_smart: 4900,
  monthly_basic: 9900, monthly_pro: 19900, monthly_business: 39900,
  yearly_basic: 99900, yearly_pro: 199900, yearly_business: 399900,
};

function adminKey() {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) return JSON.parse(keys).default;
  throw new Error("Supabase server key is not configured");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) return json({ error: "Sign-in required" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const userClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: userData, error: userError } = await userClient.auth.getUser();
    if (userError || !userData.user) return json({ error: "Invalid or expired login" }, 401);
    const userId = userData.user.id;

    const body = await req.json();
    const productCode = String(body.product_code ?? "");
    const amount = prices[productCode];
    if (!amount) return json({ error: "Unsupported product code" }, 400);

    const appId = body.app_id ? String(body.app_id) : null;
    const appProducts = ["app_html", "app_apk", "edit_html", "edit_apk"];
    if (appProducts.includes(productCode) && !appId) {
      return json({ error: "app_id is required for app purchases and edits" }, 400);
    }

    const service = createClient(supabaseUrl, adminKey(), { auth: { persistSession: false, autoRefreshToken: false } });
    if (appId) {
      const { data: app, error } = await service.from("user_apps").select("id").eq("id", appId).eq("user_id", userId).maybeSingle();
      if (error || !app) return json({ error: "App not found for this account" }, 404);
    }

    const keyId = Deno.env.get("RAZORPAY_KEY_ID");
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET");
    if (!keyId || !keySecret || !keyId.startsWith("rzp_test_")) {
      return json({ error: "Staging Test Mode credentials are not configured; live Razorpay keys are blocked" }, 500);
    }

    const receipt = crypto.randomUUID().replaceAll("-", "").slice(0, 32);
    const basic = btoa(`${keyId}:${keySecret}`);
    const rp = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: { "Authorization": `Basic ${basic}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        amount, currency: "INR", receipt, partial_payment: false,
        notes: { appora_user_id: userId, product_code: productCode, app_id: appId ?? "" },
      }),
    });
    const rpBody = await rp.json();
    if (!rp.ok || !rpBody.id) {
      console.error("Razorpay order creation failed", rp.status, rpBody?.error?.code ?? "unknown");
      return json({ error: "Razorpay could not create the test order" }, 502);
    }

    const { error: insertError } = await service.from("payment_orders").insert({
      user_id: userId, app_id: appId, product_code: productCode, amount_paise: amount,
      currency: "INR", razorpay_order_id: rpBody.id, receipt, status: "created",
      fulfillment_enabled: true,
    });
    if (insertError) {
      console.error("Payment order DB insert failed", insertError.message);
      return json({ error: "Order was created but could not be recorded; contact support before retrying" }, 500);
    }

    return json({
      order_id: rpBody.id, amount, currency: "INR",
      key_id: keyId, product_code: productCode, status: "created",
      note: "Staging Test Mode order. Entitlements are granted only after server-side captured-payment verification.",
    });
  } catch (error) {
    console.error("create-payment-order error", error);
    return json({ error: "Unable to create payment order" }, 500);
  }
});
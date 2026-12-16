import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function adminKey() {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) return JSON.parse(keys).default;
  throw new Error("Supabase server key is not configured");
}
async function fulfill(service: ReturnType<typeof createClient>, order: any) {
  if (!order.fulfillment_enabled) return { eligible: false, status: "legacy_order_not_eligible" };
  const { data, error } = await service.rpc("fulfill_payment_order", { p_order_id: order.id });
  if (error) {
    console.error("Payment fulfillment pending", error.message);
    return { pending: true };
  }
  return data;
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

    const body = await req.json();
    const orderId = String(body.razorpay_order_id ?? "").trim();
    const paymentId = String(body.razorpay_payment_id ?? "").trim();
    if (!/^order_[A-Za-z0-9]+$/.test(orderId) || !/^pay_[A-Za-z0-9]+$/.test(paymentId)) {
      return json({ error: "Valid Razorpay Order ID and Payment ID are required" }, 400);
    }

    const keyId = Deno.env.get("RAZORPAY_KEY_ID");
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET");
    if (!keyId || !keySecret || !keyId.startsWith("rzp_test_")) return json({ error: "Staging Test Mode Razorpay credentials are not configured" }, 500);

    const service = createClient(supabaseUrl, adminKey(), { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: order, error: orderError } = await service.from("payment_orders")
      .select("id,user_id,amount_paise,currency,status,razorpay_order_id,razorpay_payment_id,fulfillment_enabled,fulfillment_status")
      .eq("razorpay_order_id", orderId).eq("user_id", userData.user.id).maybeSingle();
    if (orderError || !order) return json({ error: "Order not found for this account" }, 404);

    if (order.status === "paid") {
      if (order.razorpay_payment_id !== paymentId) return json({ error: "Order is already linked to a different payment" }, 409);
      const fulfillment = await fulfill(service, order);
      return json({ verified: true, already_verified: true, status: "paid", payment_id: paymentId, signature_verified: false, fulfillment });
    }
    if (order.status !== "created") return json({ error: "Order is not in a reconcilable state" }, 409);
    if (order.razorpay_payment_id && order.razorpay_payment_id !== paymentId) return json({ error: "Order is already linked to a different payment" }, 409);

    const basic = btoa(`${keyId}:${keySecret}`);
    const response = await fetch(`https://api.razorpay.com/v1/payments/${encodeURIComponent(paymentId)}`, {
      headers: { Authorization: `Basic ${basic}` },
    });
    const payment = await response.json();
    if (!response.ok) return json({ error: "Razorpay could not confirm this payment ID" }, 502);
    if (payment.order_id !== order.razorpay_order_id || payment.amount !== order.amount_paise ||
        payment.currency !== order.currency || payment.status !== "captured" || payment.captured !== true) {
      return json({ error: "Razorpay has not confirmed a captured payment matching this order" }, 409);
    }

    const now = new Date().toISOString();
    const { data: updated, error: updateError } = await service.from("payment_orders").update({
      status: "paid", razorpay_payment_id: paymentId, signature_verified: false,
      payment_captured: true, paid_at: now, updated_at: now,
    }).eq("id", order.id).eq("user_id", userData.user.id).eq("status", "created")
      .select("id,status,razorpay_payment_id,fulfillment_enabled,fulfillment_status").maybeSingle();

    if (updateError) return json({ error: "Razorpay confirmed payment, but order status was not saved" }, 500);
    if (!updated) {
      const { data: current } = await service.from("payment_orders")
        .select("id,status,razorpay_payment_id,fulfillment_enabled,fulfillment_status").eq("id", order.id).maybeSingle();
      if (!current || current.status !== "paid" || current.razorpay_payment_id !== paymentId) {
        return json({ error: "Payment was confirmed but order update needs reconciliation" }, 409);
      }
      const fulfillment = await fulfill(service, current);
      return json({ verified: true, already_verified: true, status: "paid", payment_id: paymentId, signature_verified: false, fulfillment });
    }

    const fulfillment = await fulfill(service, updated);
    return json({ verified: true, status: "paid", payment_id: paymentId, payment_captured: true, signature_verified: false, fulfillment }, fulfillment?.pending ? 202 : 200);
  } catch (error) {
    console.error("verify-captured-payment error", error);
    return json({ error: "Unable to verify captured payment" }, 500);
  }
});
import { createClient } from "npm:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

function adminKey() {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) return JSON.parse(keys).default;
  throw new Error("Supabase server key is not configured");
}

function toHex(bytes: ArrayBuffer) {
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function safeEqualHex(a: string, b: string) {
  if (!/^[a-f0-9]{64}$/i.test(a) || !/^[a-f0-9]{64}$/i.test(b)) return false;
  let diff = 0;
  for (let i = 0; i < 64; i++) diff |= a.toLowerCase().charCodeAt(i) ^ b.toLowerCase().charCodeAt(i);
  return diff === 0;
}

async function verifySignature(rawBody: ArrayBuffer, secret: string, signature: string) {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const expected = toHex(await crypto.subtle.sign("HMAC", key, rawBody));
  return safeEqualHex(expected, signature);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const secret = Deno.env.get("RAZORPAY_WEBHOOK_SECRET");
    if (!secret) {
      console.error("RAZORPAY_WEBHOOK_SECRET is not configured");
      return json({ error: "Webhook is not configured" }, 503);
    }

    const signature = req.headers.get("x-razorpay-signature") ?? "";
    const eventId = req.headers.get("x-razorpay-event-id") ?? "";
    if (!eventId || eventId.length > 255 || !/^[a-f0-9]{64}$/i.test(signature)) {
      return json({ error: "Missing or invalid webhook headers" }, 400);
    }

    const rawBody = await req.arrayBuffer();
    if (rawBody.byteLength === 0 || rawBody.byteLength > 1_000_000) {
      return json({ error: "Invalid webhook body size" }, 413);
    }
    if (!(await verifySignature(rawBody, secret, signature))) {
      return json({ error: "Webhook signature verification failed" }, 401);
    }

    let payload: any;
    try {
      payload = JSON.parse(new TextDecoder().decode(rawBody));
    } catch {
      return json({ error: "Invalid JSON payload" }, 400);
    }

    const eventType = String(payload?.event ?? "");
    const entity = payload?.payload?.payment?.entity ?? {};
    const orderId = entity?.order_id == null ? null : String(entity.order_id);
    const paymentId = entity?.id == null ? null : String(entity.id);
    const amount = Number.isSafeInteger(entity?.amount) ? entity.amount : null;
    const currency = entity?.currency == null ? null : String(entity.currency);
    const paymentStatus = entity?.status == null ? null : String(entity.status);
    const captured = entity?.captured === true;

    const service = createClient(Deno.env.get("SUPABASE_URL")!, adminKey(), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await service.rpc("process_razorpay_webhook_event", {
      p_event_id: eventId,
      p_event_type: eventType,
      p_razorpay_order_id: orderId,
      p_razorpay_payment_id: paymentId,
      p_amount_paise: amount,
      p_currency: currency,
      p_payment_status: paymentStatus,
      p_payment_captured: captured,
    });
    if (error) {
      console.error("Razorpay webhook processing failed", error.message);
      return json({ error: "Webhook processing is pending; Razorpay may retry" }, 503);
    }
    return json({ received: true, result: data }, 200);
  } catch (error) {
    console.error("Razorpay webhook handler error", error);
    return json({ error: "Unable to process webhook" }, 500);
  }
});
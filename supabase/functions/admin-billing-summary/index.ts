import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status, headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) return reply({ error: "Sign-in required" }, 401);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY")!;
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    if (!url || !anon || !service) return reply({ error: "Server configuration unavailable" }, 500);
    const userClient = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const token = auth.slice(7);
    const { data, error } = await userClient.auth.getUser(token);
    if (error || !data.user) return reply({ error: "Invalid session" }, 401);
    if ((data.user.email ?? "").toLowerCase() !== "mahenderdeshwalia@gmail.com") return reply({ error: "Admin access required" }, 403);

    const db = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });
    const [profiles, apps, accounts, orders, subs, entitlements, grants] = await Promise.all([
      db.from("customer_profiles").select("user_id,full_name,email,phone,created_at").order("created_at", { ascending: false }).limit(500),
      db.from("user_apps").select("user_id"),
      db.schema("appora_private").from("credit_accounts").select("user_id,balance,updated_at"),
      db.from("payment_orders").select("id,user_id,product_code,amount_paise,currency,status,created_at,paid_at,fulfillment_status").order("created_at", { ascending: false }).limit(500),
      db.schema("appora_private").from("billing_subscriptions").select("user_id,plan_code,billing_interval,status,starts_at,ends_at").order("ends_at", { ascending: false }).limit(500),
      db.schema("appora_private").from("app_entitlements").select("user_id,app_id,entitlement_type,app_format,created_at,used_at").order("created_at", { ascending: false }).limit(500),
      db.schema("appora_private").from("credit_grants").select("user_id,grant_type,source,granted_amount,remaining_amount,expires_at,created_at").order("created_at", { ascending: false }).limit(500),
    ]);
    const errors = [profiles,apps,accounts,orders,subs,entitlements,grants].filter(x => x.error);
    if (errors.length) return reply({ error: "Unable to load complete billing report" }, 500);
    const appCounts: Record<string, number> = {};
    for (const row of apps.data ?? []) appCounts[row.user_id] = (appCounts[row.user_id] ?? 0) + 1;
    const balances = Object.fromEntries((accounts.data ?? []).map((x: any) => [x.user_id, x.balance]));
    return reply({
      customers: (profiles.data ?? []).map((p: any) => ({ ...p, apps_created: appCounts[p.user_id] ?? 0, credit_balance: balances[p.user_id] ?? 0 })),
      payments: orders.data ?? [], subscriptions: subs.data ?? [],
      entitlements: entitlements.data ?? [], credit_grants: grants.data ?? [],
      limits: { customers: 500, payments: 500, subscriptions: 500, entitlements: 500, credit_grants: 500 }
    });
  } catch (_e) {
    return reply({ error: "Unexpected server error" }, 500);
  }
});
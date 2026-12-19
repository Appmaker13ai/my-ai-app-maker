-- Add covering indexes for all foreign keys flagged by the Supabase Performance Advisor.
-- These indexes are additive and do not alter existing rows or credit/payment behavior.
create index if not exists app_entitlements_app_id_idx
  on appora_private.app_entitlements (app_id);
create index if not exists app_entitlements_user_id_idx
  on appora_private.app_entitlements (user_id);
create index if not exists billing_subscriptions_user_id_idx
  on appora_private.billing_subscriptions (user_id);
create index if not exists credit_ledger_grant_id_idx
  on appora_private.credit_ledger (grant_id);
create index if not exists ai_edit_jobs_app_id_idx
  on public.ai_edit_jobs (app_id);
create index if not exists ai_edit_jobs_saved_app_id_idx
  on public.ai_edit_jobs (saved_app_id);
create index if not exists ai_generation_jobs_saved_app_id_idx
  on public.ai_generation_jobs (saved_app_id);
create index if not exists payment_orders_app_id_idx
  on public.payment_orders (app_id);
create index if not exists support_messages_user_id_idx
  on public.support_messages (user_id);
